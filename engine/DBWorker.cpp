#include "DBWorker.h"

#include <QDebug>

static const QString LocalDBPath = "local.db";

void db::DBWorker::processLoop()
{
    remoteDB_ = QSqlDatabase::addDatabase("QMYSQL", "remote");
    localDB_ = QSqlDatabase::addDatabase("QSQLITE", "local");

    TryOpenLocal();
    TryOpenRemote();
    EnsureRemoteSchema();

    while (running) {
        Task task = queue.take();
        if (task.action)
            task.action();
    }

    this->deleteLater();
}

db::DBWorker::~DBWorker()
{
    qDebug() << "DBWorker finished";
    if (remoteDB_.isOpen()) {
        remoteDB_.close();
    }

    if (localDB_.isOpen()) {
        localDB_.close();
    }
}

bool db::DBWorker::TryOpenRemote()
{
    bool result = true;
    if (!remoteDB_.isOpen()) { // open remote connection
        remoteDB_.setHostName(db::host);
        remoteDB_.setDatabaseName(db::dbName);
        remoteDB_.setUserName(db::user);
        remoteDB_.setPassword(db::password);
        // Connector/C 3.4 по умолчанию проверяет сертификат сервера — у MySQL 8 он
        // самоподписанный. Отключаем проверку, оставляя само TLS-шифрование.
        remoteDB_.setConnectOptions("MYSQL_OPT_SSL_VERIFY_SERVER_CERT=0;MYSQL_OPT_CONNECT_TIMEOUT=10");
        if (!remoteDB_.open()) {
            qWarning() << "Failed to open server MySQL DB:" << remoteDB_.lastError()
                       << "| host:" << db::host << "db:" << db::dbName << "user:" << db::user;
            qWarning() << "SQL drivers available:" << QSqlDatabase::drivers();
            qWarning() << "MARIADB_PLUGIN_DIR:" << qgetenv("MARIADB_PLUGIN_DIR");
            result = false;
        }
    }

    return result;
}

bool db::DBWorker::TryOpenLocal()
{
    bool result = true;
    if (!localDB_.isOpen()) { // open local connection
        bool firstTime = !QFile::exists(LocalDBPath);
        localDB_.setDatabaseName(LocalDBPath);

        if (!localDB_.open()) {
            qWarning() << "Failed to open local SQLite DB:" << localDB_.lastError();
            result = false;
        }

        if (firstTime) {
            QSqlQuery query(localDB_);
            if (!query.exec(R"(
                           CREATE TABLE IF NOT EXISTS history (
                               id INTEGER PRIMARY KEY AUTOINCREMENT,
                               user_id INTEGER NOT NULL,
                               amount INTEGER NOT NULL,
                               created_at TEXT DEFAULT (DATETIME('now')),
                               is_committed INTEGER NOT NULL DEFAULT 1
                           )
                       )")) {
                qWarning() << "Failed to create history table:" << query.lastError();
                result = false;
            }
        }

        // Локальная очередь выручки: создаётся всегда (не только на новой базе),
        // чтобы существующие терминалы получили её после обновления ПО.
        {
            QSqlQuery query(localDB_);
            if (!query.exec(R"(
                           CREATE TABLE IF NOT EXISTS revenue_queue (
                               id INTEGER PRIMARY KEY AUTOINCREMENT,
                               terminal_id TEXT NOT NULL,
                               payment_type TEXT NOT NULL,
                               amount INTEGER NOT NULL,
                               user_id INTEGER,
                               created_at TEXT DEFAULT (DATETIME('now'))
                           )
                       )")) {
                qWarning() << "Failed to create revenue_queue table:" << query.lastError();
                result = false;
            }
        }

        // миграция: колонка id_code (сначала проверяем, чтобы не сыпать ошибками)
        QSqlQuery cols(localDB_);
        bool hasIdCode = false;
        if (cols.exec("PRAGMA table_info(history)")) {
            while (cols.next()) {
                if (cols.value(1).toString() == "id_code")
                    hasIdCode = true;
            }
        }
        if (!hasIdCode) {
            QSqlQuery migrate(localDB_);
            if (!migrate.exec("ALTER TABLE history ADD COLUMN id_code TEXT")) {
                qWarning() << "Failed to add id_code column:" << migrate.lastError().databaseText();
            }
        }
    }

    return result;
}

void db::DBWorker::EnsureRemoteSchema()
{
    if (!TryOpenRemote()) {
        return;
    }

    QSqlQuery query(remoteDB_);

    if (!query.exec("CREATE TABLE IF NOT EXISTS posts ("
                    "id_code VARCHAR(32) PRIMARY KEY, "
                    "wash_id INT NOT NULL, "
                    "post_no INT NOT NULL DEFAULT 0, "
                    "blocked TINYINT NOT NULL DEFAULT 0)")) {
        qWarning() << "Failed to create posts table:" << query.lastError();
    }

    if (!query.exec("CREATE TABLE IF NOT EXISTS washes ("
                    "id INT PRIMARY KEY, "
                    "name VARCHAR(64), "
                    "blocked TINYINT NOT NULL DEFAULT 0)")) {
        qWarning() << "Failed to create washes table:" << query.lastError();
    }

    // Админ-панель терминала: администраторы и настройки интерфейса/тарифов
    if (!query.exec("CREATE TABLE IF NOT EXISTS admins ("
                    "id INT AUTO_INCREMENT PRIMARY KEY, "
                    "phone VARCHAR(20) NOT NULL UNIQUE, "
                    "password CHAR(64) NOT NULL)")) {
        qWarning() << "Failed to create admins table:" << query.lastError();
    }

    if (!query.exec("CREATE TABLE IF NOT EXISTS terminal_settings ("
                    "name VARCHAR(64) PRIMARY KEY, "
                    "value TEXT NOT NULL, "
                    "updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP)")) {
        qWarning() << "Failed to create terminal_settings table:" << query.lastError();
    }

    // Учёт выручки по терминалам: наличные / банковская карта / СБП.
    // user_id NULL — пополнение без входа в личный кабинет (гость).
    if (!query.exec("CREATE TABLE IF NOT EXISTS revenue_log ("
                    "id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, "
                    "terminal_id VARCHAR(32) NOT NULL, "
                    "payment_type VARCHAR(8) NOT NULL, "
                    "amount INT NOT NULL, "
                    "user_id INT UNSIGNED NULL, "
                    "created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP, "
                    "INDEX idx_rev_term_time (terminal_id, created_at), "
                    "INDEX idx_rev_type_time (payment_type, created_at))")) {
        qWarning() << "Failed to create revenue_log table:" << query.lastError();
    }

    // Счётчики ПЛК: одна актуальная строка на терминал (upsert) — из неё
    // админка считает все поступления (наличные/безнал за сутки и всего).
    if (!query.exec("CREATE TABLE IF NOT EXISTS plc_counters ("
                    "terminal_id VARCHAR(32) PRIMARY KEY, "
                    "session_id BIGINT UNSIGNED NOT NULL DEFAULT 0, "
                    "advance INT UNSIGNED NOT NULL DEFAULT 0, "
                    "session_balance INT UNSIGNED NOT NULL DEFAULT 0, "
                    "discount INT UNSIGNED NOT NULL DEFAULT 0, "
                    "cashbox BIGINT UNSIGNED NOT NULL DEFAULT 0, "
                    "cash_day BIGINT UNSIGNED NOT NULL DEFAULT 0, "
                    "cashless_day BIGINT UNSIGNED NOT NULL DEFAULT 0, "
                    "cash_total BIGINT UNSIGNED NOT NULL DEFAULT 0, "
                    "cashless_total BIGINT UNSIGNED NOT NULL DEFAULT 0, "
                    "updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP "
                    "ON UPDATE CURRENT_TIMESTAMP)")) {
        qWarning() << "Failed to create plc_counters table:" << query.lastError();
    }

    // История снимков — для проверки динамики и сверки суток.
    if (!query.exec("CREATE TABLE IF NOT EXISTS plc_counters_log ("
                    "id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, "
                    "terminal_id VARCHAR(32) NOT NULL, "
                    "cash_day BIGINT UNSIGNED NOT NULL DEFAULT 0, "
                    "cashless_day BIGINT UNSIGNED NOT NULL DEFAULT 0, "
                    "cash_total BIGINT UNSIGNED NOT NULL DEFAULT 0, "
                    "cashless_total BIGINT UNSIGNED NOT NULL DEFAULT 0, "
                    "cashbox BIGINT UNSIGNED NOT NULL DEFAULT 0, "
                    "created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP, "
                    "INDEX idx_plc_log (terminal_id, created_at))")) {
        qWarning() << "Failed to create plc_counters_log table:" << query.lastError();
    }

    // миграция: привязка пополнений к посту. Проверяем наличие колонки,
    // чтобы не сыпать в лог "Duplicate column name 'id_code'".
    bool hasIdCodeColumn = false;
    if (query.exec("SHOW COLUMNS FROM history LIKE 'id_code'"))
        hasIdCodeColumn = query.next();

    if (!hasIdCodeColumn) {
        if (!query.exec("ALTER TABLE history ADD COLUMN id_code VARCHAR(32) NULL"))
            qWarning() << "remote history.id_code:" << query.lastError().databaseText();
    }
}

void db::DBWorker::ReloadConnection()
{
    qWarning() << "RELOAD";
    remoteDB_.close();
    TryOpenRemote();
}

void db::DBWorker::WriteNewBalance(unsigned userId, unsigned newBalance, QString idCode)
{
    SendLocalHistory();
    SendLocalRevenue();

    if (TryOpenRemote() && TryOpenLocal()) {
        QSqlQuery localQuery(localDB_);
        localQuery.prepare("SELECT id, amount, created_at FROM history WHERE user_id = :uid AND is_committed = 1");
        localQuery.bindValue(":uid", userId);
        if (localQuery.exec()) {
            QList<QVariantList> committedRows;
            while (localQuery.next()) {
                QVariantList row;
                row << localQuery.value("id") // 0
                    << userId // 1
                    << localQuery.value("amount") // 2
                    << localQuery.value("created_at"); // 3
                committedRows.append(row);
            }

            QSqlQuery remoteQuery(remoteDB_);
            for (const QVariantList& row : committedRows) {
                remoteQuery.prepare("INSERT INTO history (user_id, amount, created_at, is_committed, id_code) "
                                    "VALUES (:uid, :am, :created, 1, :code)");
                remoteQuery.bindValue(":uid", row[1]);
                remoteQuery.bindValue(":am", row[2]);
                remoteQuery.bindValue(":created", row[3]);
                remoteQuery.bindValue(":code", idCode);

                if (!remoteQuery.exec()) {
                    ReloadConnection();
                    return;
                }
            }

            remoteQuery.prepare("Update users set balance = :bal WHERE id = :id");
            remoteQuery.bindValue(":bal", newBalance);
            remoteQuery.bindValue(":id", userId);

            if (!remoteQuery.exec()) {
                ReloadConnection();
                return;
            }

            if (!committedRows.isEmpty()) {
                QStringList ids;
                for (const auto& row : committedRows)
                    ids << row[0].toString();

                localQuery.prepare("DELETE FROM history WHERE id IN (" + ids.join(",") + ")");
                if (!localQuery.exec()) {
                    return;
                }
            }

            return;
        }
    }

    ReloadConnection();
    return;
}

void db::DBWorker::Pulse(quint64 requestId, unsigned userId)
{
    if (TryOpenRemote()) {
        QSqlQuery query(remoteDB_);
        query.prepare(R"(
            UPDATE users SET last_heartbeat = NOW()
            WHERE id = :userId AND (
                is_active = 1 AND TIMESTAMPDIFF(SECOND, last_heartbeat, NOW()) < 10
            )
        )");
        query.bindValue(":userId", userId);

        if (query.exec()) {
            emit PulseResult(requestId, db::QueryStatus::Success);
            return;
        } else {
            qWarning() << "Pulse query failed" << ":" << query.lastError();
        }
    }

    emit PulseResult(requestId, db::QueryStatus::DbError);
    ReloadConnection();
}

void db::DBWorker::TryLogout(unsigned userId)
{
    {
        QSqlQuery query(localDB_);
        query.prepare("UPDATE history SET is_committed = 0 WHERE user_id = :uid");
        query.bindValue(":uid", userId);
        if (!query.exec()) {
            qWarning() << "Failed to mark local topups uncommitted:" << query.lastError();
        }
    }

    if (TryOpenRemote()) {
        QSqlQuery query(remoteDB_);
        query.prepare(R"(
            UPDATE users SET is_active = 0
            WHERE id = :userId AND (
                is_active = 1 AND TIMESTAMPDIFF(SECOND, last_heartbeat, NOW()) < 10
            )
        )");
        query.bindValue(":userId", userId);

        if (!query.exec()) {
            qWarning() << "Logout query failed" << ":" << query.lastError();
        } else {
            return;
        }
    }

    ReloadConnection();
}

void db::DBWorker::TryLogin(quint64 requestId, QString phone, QString passwd)
{
    if (TryOpenRemote()) {
        QSqlQuery query(remoteDB_);

        // Сначала проверяем таблицу администраторов: вход по админ-номеру
        // открывает админ-панель терминала, а не личный кабинет.
        query.prepare("SELECT id FROM admins WHERE phone = :phone AND password = :pass");
        query.bindValue(":phone", phone);
        query.bindValue(":pass", passwd);
        if (query.exec() && query.next()) {
            emit TryLoginResult(requestId, QueryStatus::AdminSuccess, std::nullopt);
            return;
        }

        query.prepare("SELECT * FROM users WHERE phone = :phone AND password = :pass");
        query.bindValue(":phone", phone);
        query.bindValue(":pass", passwd);

        if (!query.exec()) {
            qWarning() << "TryLogin query failed" << ":" << query.lastError();
        } else {
            if (query.next()) {
                unsigned id = query.value("id").toUInt();
                QString phoneStr = query.value("phone").toString();
                QString passwdStr = query.value("password").toString();
                unsigned balance = query.value("balance").toUInt();
                db::UserData uData(id, phoneStr, passwdStr, balance);

                query.prepare(R"(
                    UPDATE users
                    SET is_active = 1, last_heartbeat = NOW()
                    WHERE id = :userId AND (
                        is_active = 0
                        OR TIMESTAMPDIFF(SECOND, last_heartbeat, NOW()) > 10
                    )
                )");
                query.bindValue(":userId", uData.userId);

                if (query.exec()) {
                    if (query.numRowsAffected() == 1) {
                        emit TryLoginResult(requestId, db::QueryStatus::Success, uData);
                    } else {
                        emit TryLoginResult(requestId, db::QueryStatus::Duplicate, std::nullopt);
                    }

                    return;
                } else {
                    qWarning() << "Login query failed" << ":" << query.lastError();
                }
            } else {
                emit TryLoginResult(requestId, QueryStatus::NotFound, std::nullopt);
                return;
            }
        }
    }

    emit TryLoginResult(requestId, db::QueryStatus::DbError, std::nullopt);
    ReloadConnection();
}

void db::DBWorker::AddUser(quint64 requestId, QString phone, QString passwd, unsigned initialBalance)
{
    if (TryOpenRemote()) {
        QSqlQuery query(remoteDB_);
        query.prepare("INSERT INTO users(phone, password, balance) VALUES (:phone, :passwd, :balance)");
        query.bindValue(":phone", phone);
        query.bindValue(":passwd", passwd);
        query.bindValue(":balance", initialBalance);

        if (query.exec()) {
            emit AddUserResult(requestId, QueryStatus::Success);
            return;
        } else {
            qWarning() << "AddUser query failed" << ":" << query.lastError();

            auto err = query.lastError();
            if (err.nativeErrorCode() == "1062") { // duplicate
                emit AddUserResult(requestId, QueryStatus::Duplicate);
                return;
            }
        }
    }

    emit AddUserResult(requestId, QueryStatus::DbError);
    ReloadConnection();
}

void db::DBWorker::GetUserHistory(quint64 requestId, unsigned userId)
{
    QVector<db::historyElem> result;

    if (TryOpenRemote()) {
        QSqlQuery query(remoteDB_);
        query.prepare("SELECT * FROM history WHERE user_id = :id AND is_committed = 1");
        query.bindValue(":id", userId);

        if (query.exec()) {
            while (query.next()) {
                db::historyElem elem;

                elem.id = query.value("id").toUInt();
                elem.userId = query.value("user_id").toUInt();
                elem.amount = query.value("amount").toInt();
                elem.createdAt = query.value("created_at").toDateTime();

                result.push_back(elem);
            }

            emit GetUserHistoryResult(requestId, QueryStatus::Success, result);
            return;
        } else {
            qWarning() << "GetUserHistory query failed" << ":" << query.lastError();
        }
    }

    emit GetUserHistoryResult(requestId, QueryStatus::DbError, result);
    ReloadConnection();
}

void db::DBWorker::AddToHistory(unsigned userId, int added, QString idCode)
{
    QSqlQuery query(localDB_);
    query.prepare("INSERT INTO history (user_id, amount, is_committed, id_code) VALUES (:user_id, :amount, 1, :code)");
    query.bindValue(":user_id", userId);
    query.bindValue(":amount", added);
    query.bindValue(":code", idCode);
    if (!query.exec()) {
        qWarning() << "Failed to insert topup into local history:" << query.lastError();
    }
}

void db::DBWorker::SendLocalHistory()
{
    if (TryOpenRemote() && TryOpenLocal()) {
        QSqlQuery localQuery(localDB_);
        localQuery.prepare("SELECT user_id, amount, created_at, id_code FROM history WHERE is_committed = 0");
        if (localQuery.exec()) {
            QList<QVariantList> uncommittedRows;
            while (localQuery.next()) {
                QVariantList row;
                row << localQuery.value("user_id")
                    << localQuery.value("amount")
                    << localQuery.value("created_at")
                    << localQuery.value("id_code");
                uncommittedRows.append(row);
            }

            QSqlQuery remoteQuery(remoteDB_);
            for (const QVariantList& row : uncommittedRows) {
                remoteQuery.prepare("INSERT INTO history (user_id, amount, created_at, is_committed, id_code) "
                                    "VALUES (:uid, :am, :created, 0, :code)");
                remoteQuery.bindValue(":uid", row[0]);
                remoteQuery.bindValue(":am", row[1]);
                remoteQuery.bindValue(":created", row[2]);
                remoteQuery.bindValue(":code", row[3]);

                if (!remoteQuery.exec()) {
                    return;
                }
            }

            if (!uncommittedRows.isEmpty()) {
                QStringList ids;
                for (const auto& row : uncommittedRows) {
                    ids << row[0].toString();
                }

                localQuery.prepare("DELETE FROM history WHERE id IN (" + ids.join(",") + ")");
                if (!localQuery.exec()) {
                    return;
                }
            }
        }
    }
}

bool db::DBWorker::QueryBlockedState(const QString& code, bool* blocked, db::QueryStatus* status)
{
    if (!TryOpenRemote()) {
        *status = db::QueryStatus::DbError;
        return false;
    }

    QSqlQuery query(remoteDB_);
    query.prepare("SELECT p.blocked AS post_blocked, IFNULL(w.blocked, 0) AS wash_blocked "
                  "FROM posts p LEFT JOIN washes w ON w.id = p.wash_id "
                  "WHERE p.id_code = :code");
    query.bindValue(":code", code);

    if (!query.exec()) {
        qWarning() << "Blocked-state query failed:" << query.lastError();
        // таблиц может ещё не быть — считаем пост не заблокированным,
        // чтобы проблема со схемой не вырубила все терминалы
        *blocked = false;
        *status = db::QueryStatus::Success;
        ReloadConnection();
        return true;
    }

    if (query.next()) {
        *blocked = (query.value("post_blocked").toInt() != 0)
            || (query.value("wash_blocked").toInt() != 0);
        *status = db::QueryStatus::Success;
        return true;
    }

    *status = db::QueryStatus::NotFound;
    return true;
}

void db::DBWorker::ValidateIdCode(quint64 requestId, QString code)
{
    bool blocked = false;
    db::QueryStatus status = db::QueryStatus::DbError;
    QueryBlockedState(code, &blocked, &status);
    emit ValidateIdCodeResult(requestId, status, blocked);
}

void db::DBWorker::CheckBlockStatus(quint64 requestId, QString code)
{
    bool blocked = false;
    db::QueryStatus status = db::QueryStatus::DbError;
    QueryBlockedState(code, &blocked, &status);
    emit BlockStatusResult(requestId, status == db::QueryStatus::Success ? blocked : false);
}

// ============================================================
// Админ-панель: настройки интерфейса и тарифов (terminal_settings)
// ============================================================

void db::DBWorker::LoadTerminalSettings(quint64 requestId)
{
    QVariantMap settings;
    if (TryOpenRemote()) {
        QSqlQuery query(remoteDB_);
        if (query.exec("SELECT name, value FROM terminal_settings")) {
            while (query.next())
                settings.insert(query.value(0).toString(), query.value(1).toString());
        } else {
            qWarning() << "LoadTerminalSettings failed:" << query.lastError();
        }
    }
    emit TerminalSettingsResult(requestId, settings);
}

void db::DBWorker::SaveTerminalSettings(quint64 requestId, QVariantMap settings)
{
    bool ok = false;
    if (TryOpenRemote()) {
        QSqlQuery query(remoteDB_);
        query.prepare("INSERT INTO terminal_settings (name, value) VALUES (:name, :value) "
                      "ON DUPLICATE KEY UPDATE value = :value2");
        ok = true;
        for (auto it = settings.constBegin(); it != settings.constEnd(); ++it) {
            query.bindValue(":name", it.key());
            const QString v = it.value().toString();
            query.bindValue(":value", v);
            query.bindValue(":value2", v);
            if (!query.exec()) {
                qWarning() << "SaveTerminalSettings" << it.key() << "failed:" << query.lastError();
                ok = false;
                break;
            }
        }
    }
    emit TerminalSettingsSaved(requestId, ok);
}

// ============================================================
// Учёт выручки (revenue_log): наличные / карта / СБП по терминалам
// ============================================================

void db::DBWorker::AddRevenueLog(int amount, QString paymentType, unsigned userId, QString idCode)
{
    // при каждой записи пробуем заодно отправить то, что накопилось офлайн
    SendLocalRevenue();

    if (TryOpenRemote()) {
        QSqlQuery query(remoteDB_);
        query.prepare("INSERT INTO revenue_log (terminal_id, payment_type, amount, user_id) "
                      "VALUES (:tid, :ptype, :amount, :uid)");
        query.bindValue(":tid", idCode.isEmpty() ? QString("unknown") : idCode);
        query.bindValue(":ptype", paymentType);
        query.bindValue(":amount", amount);
        // пустой QVariant => NULL: пополнение без входа в ЛК (гость)
        query.bindValue(":uid", userId > 0 ? QVariant(static_cast<qulonglong>(userId)) : QVariant());

        if (query.exec())
            return;

        qWarning() << "AddRevenueLog insert failed:" << query.lastError();
    }

    // Нет связи с БД — копим локально, отправим при следующей возможности.
    QSqlQuery localQuery(localDB_);
    localQuery.prepare("INSERT INTO revenue_queue (terminal_id, payment_type, amount, user_id) "
                       "VALUES (:tid, :ptype, :amount, :uid)");
    localQuery.bindValue(":tid", idCode.isEmpty() ? QString("unknown") : idCode);
    localQuery.bindValue(":ptype", paymentType);
    localQuery.bindValue(":amount", amount);
    if (userId > 0)
        localQuery.bindValue(":uid", static_cast<long long>(userId));
    else
        localQuery.bindValue(":uid", QVariant());

    if (!localQuery.exec())
        qWarning() << "AddRevenueLog local queue failed:" << localQuery.lastError();
}

void db::DBWorker::ReportPlcCounters(QString idCode, quint32 sessionId,
                                     quint16 advance, quint16 sessionBalance, quint16 discount,
                                     quint32 cashbox, quint32 cashDay, quint32 cashlessDay,
                                     quint32 cashTotal, quint32 cashlessTotal)
{
    if (idCode.isEmpty())
        return;

    if (!TryOpenRemote())
        return;

    QSqlQuery query(remoteDB_);
    query.prepare(
        "INSERT INTO plc_counters (terminal_id, session_id, advance, session_balance, "
        "discount, cashbox, cash_day, cashless_day, cash_total, cashless_total) "
        "VALUES (:tid, :sid, :adv, :sbal, :disc, :cbox, :cday, :clday, :ctot, :cltot) "
        "ON DUPLICATE KEY UPDATE "
        "session_id=VALUES(session_id), advance=VALUES(advance), "
        "session_balance=VALUES(session_balance), discount=VALUES(discount), "
        "cashbox=VALUES(cashbox), cash_day=VALUES(cash_day), "
        "cashless_day=VALUES(cashless_day), cash_total=VALUES(cash_total), "
        "cashless_total=VALUES(cashless_total)");
    query.bindValue(":tid", idCode);
    query.bindValue(":sid", static_cast<qulonglong>(sessionId));
    query.bindValue(":adv", advance);
    query.bindValue(":sbal", sessionBalance);
    query.bindValue(":disc", discount);
    query.bindValue(":cbox", static_cast<qulonglong>(cashbox));
    query.bindValue(":cday", static_cast<qulonglong>(cashDay));
    query.bindValue(":clday", static_cast<qulonglong>(cashlessDay));
    query.bindValue(":ctot", static_cast<qulonglong>(cashTotal));
    query.bindValue(":cltot", static_cast<qulonglong>(cashlessTotal));

    if (!query.exec()) {
        qWarning() << "ReportPlcCounters upsert failed:" << query.lastError();
        return;
    }

    // История пишется не чаще раза в 10 минут на терминал — чтобы не пухла.
    QSqlQuery hist(remoteDB_);
    hist.prepare(
        "INSERT INTO plc_counters_log (terminal_id, cash_day, cashless_day, "
        "cash_total, cashless_total, cashbox) "
        "SELECT :tid, :cday, :clday, :ctot, :cltot, :cbox FROM DUAL "
        "WHERE NOT EXISTS (SELECT 1 FROM plc_counters_log "
        "WHERE terminal_id=:tid2 AND created_at > NOW() - INTERVAL 10 MINUTE)");
    hist.bindValue(":tid", idCode);
    hist.bindValue(":tid2", idCode);
    hist.bindValue(":cday", static_cast<qulonglong>(cashDay));
    hist.bindValue(":clday", static_cast<qulonglong>(cashlessDay));
    hist.bindValue(":ctot", static_cast<qulonglong>(cashTotal));
    hist.bindValue(":cltot", static_cast<qulonglong>(cashlessTotal));
    hist.bindValue(":cbox", static_cast<qulonglong>(cashbox));
    if (!hist.exec())
        qWarning() << "ReportPlcCounters history failed:" << hist.lastError();
}

void db::DBWorker::SendLocalRevenue()
{
    if (!TryOpenLocal())
        return;

    QSqlQuery localQuery(localDB_);
    localQuery.prepare("SELECT id, terminal_id, payment_type, amount, user_id, created_at "
                       "FROM revenue_queue ORDER BY id");
    if (!localQuery.exec())
        return;

    QList<QVariantList> rows;
    while (localQuery.next()) {
        QVariantList row;
        row << localQuery.value("id")
            << localQuery.value("terminal_id")
            << localQuery.value("payment_type")
            << localQuery.value("amount")
            << localQuery.value("user_id")
            << localQuery.value("created_at");
        rows.append(row);
    }

    if (rows.isEmpty() || !TryOpenRemote())
        return;

    QSqlQuery remoteQuery(remoteDB_);
    QStringList sentIds;
    for (const QVariantList& row : rows) {
        remoteQuery.prepare("INSERT INTO revenue_log (terminal_id, payment_type, amount, user_id, created_at) "
                            "VALUES (:tid, :ptype, :amount, :uid, :created)");
        remoteQuery.bindValue(":tid", row[1]);
        remoteQuery.bindValue(":ptype", row[2]);
        remoteQuery.bindValue(":amount", row[3]);
        remoteQuery.bindValue(":uid", row[4]);
        remoteQuery.bindValue(":created", row[5]);

        if (!remoteQuery.exec()) {
            qWarning() << "SendLocalRevenue flush failed:" << remoteQuery.lastError();
            return; // отправим остаток в следующий раз
        }
        sentIds << row[0].toString();
    }

    localQuery.prepare("DELETE FROM revenue_queue WHERE id IN (" + sentIds.join(",") + ")");
    if (!localQuery.exec())
        qWarning() << "SendLocalRevenue cleanup failed:" << localQuery.lastError();
}

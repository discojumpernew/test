#ifndef DBWORKER_H
#define DBWORKER_H

#include <QDateTime>
#include <QObject>
#include <QtCore>
#include <QtSql>

#include <optional>

#include "MPMCBlockingQueue.h"

namespace db {

extern QString host;
extern QString dbName;
extern QString user;
extern QString password;

enum class QueryStatus {
    Success,
    NotFound,
    Duplicate,
    DbError,
    AdminSuccess
};

struct UserData {
    UserData() = default;
    UserData(unsigned id, QString phone_, QString password_, unsigned balance_)
        : userId(id)
        , phone(std::move(phone_))
        , password(std::move(password_))
        , balance(balance_)
    {
    }

    unsigned userId;
    QString phone;
    QString password;
    unsigned balance;
};

struct historyElem {
    Q_GADGET

    Q_PROPERTY(unsigned id MEMBER id)
    Q_PROPERTY(unsigned userId MEMBER userId)
    Q_PROPERTY(int amount MEMBER amount)
    Q_PROPERTY(QDateTime createdAt MEMBER createdAt)

public:
    unsigned id;
    unsigned userId;
    int amount;
    QDateTime createdAt;
};

struct Task {
    quint64 requestId;
    std::function<void()> action;
};

class DBWorker : public QObject {
    Q_OBJECT
public slots:
    void processLoop();

public:
    ~DBWorker();

    MPMCBlockingQueue<Task> queue;
    std::atomic_bool running { true };

    void TryLogin(quint64 requestId, QString phone, QString passwd);
    void TryLogout(unsigned userId);
    void AddToHistory(unsigned userId, int added, QString idCode);
    void AddUser(quint64 requestId, QString phone, QString passwd, unsigned initialBalance);
    void Pulse(quint64 requestId, unsigned userId);
    void GetUserHistory(quint64 requestId, unsigned userId);
    void WriteNewBalance(unsigned userId, unsigned newBalance, QString idCode);

    void ValidateIdCode(quint64 requestId, QString code);
    void CheckBlockStatus(quint64 requestId, QString code);
    void EnsureRemoteSchema();

    // Учёт выручки: каждая оплата (cash/card/sbp) пишется в revenue_log.
    // userId = 0 означает гостя (пополнение без входа в ЛК).
    void AddRevenueLog(int amount, QString paymentType, unsigned userId, QString idCode);

    // Снимок платёжных счётчиков ПЛК (наличные/безнал: сутки, всего, касса).
    // Хранится по одной актуальной строке на терминал (upsert) + история.
    void ReportPlcCounters(QString idCode, quint32 sessionId,
                           quint16 advance, quint16 sessionBalance, quint16 discount,
                           quint32 cashbox, quint32 cashDay, quint32 cashlessDay,
                           quint32 cashTotal, quint32 cashlessTotal);

    void LoadTerminalSettings(quint64 requestId);
    void SaveTerminalSettings(quint64 requestId, QVariantMap settings);

signals:
    void TryLoginResult(quint64, QueryStatus, std::optional<UserData>);
    void AddUserResult(quint64, QueryStatus);
    void PulseResult(quint64, QueryStatus);
    void GetUserHistoryResult(quint64, QueryStatus, QVector<historyElem>);
    void ValidateIdCodeResult(quint64, QueryStatus, bool blocked);
    void BlockStatusResult(quint64, bool blocked);
    void TerminalSettingsResult(quint64, QVariantMap);
    void TerminalSettingsSaved(quint64, bool ok);

private:
    bool TryOpenRemote();
    bool TryOpenLocal();

    void SendLocalHistory();
    void SendLocalRevenue();
    void ReloadConnection();
    bool QueryBlockedState(const QString& code, bool* blocked, db::QueryStatus* status);

    QSqlDatabase remoteDB_;
    QSqlDatabase localDB_;
};
}

#endif // DBWORKER_H

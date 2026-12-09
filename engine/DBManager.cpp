#include "DBManager.h"

QString db::host;
QString db::dbName;
QString db::user;
QString db::password;

QString db::DBManager::HashPassword(const QString& password)
{
    QByteArray hash = QCryptographicHash::hash(password.toUtf8(), QCryptographicHash::Sha256);
    return hash.toHex();
}

db::DBManager::DBManager(QObject* parent)
    : QObject(parent)
{
    worker_ = new DBWorker;
    worker_->moveToThread(&workerThread_);

    connect(worker_, &DBWorker::TryLoginResult, this, &DBManager::TryLoginResult, Qt::QueuedConnection);
    connect(worker_, &DBWorker::AddUserResult, this, &DBManager::AddUserResult, Qt::QueuedConnection);
    connect(worker_, &DBWorker::PulseResult, this, &DBManager::PulseResult, Qt::QueuedConnection);
    connect(worker_, &DBWorker::GetUserHistoryResult, this, &DBManager::GetUserHistoryResult, Qt::QueuedConnection);
    connect(worker_, &DBWorker::ValidateIdCodeResult, this, &DBManager::ValidateIdCodeResult, Qt::QueuedConnection);
    connect(worker_, &DBWorker::BlockStatusResult, this, &DBManager::BlockStatusResult, Qt::QueuedConnection);
    connect(worker_, &DBWorker::TerminalSettingsResult, this, &DBManager::TerminalSettingsResult, Qt::QueuedConnection);
    connect(worker_, &DBWorker::TerminalSettingsSaved, this, &DBManager::TerminalSettingsSaved, Qt::QueuedConnection);

    connect(&workerThread_, &QThread::started, worker_, &DBWorker::processLoop);
    workerThread_.start();
}

db::DBManager::~DBManager()
{
    worker_->running.store(false);
    // пустую задачу, чтобы разбудить worker_
    worker_->queue.push(Task {});
    workerThread_.quit();
    workerThread_.wait();
}

void db::DBManager::TryLogin(quint64 requestId, QString phone, QString passwd)
{
    Task task;
    task.requestId = requestId;
    QString pass = std::move(DBManager::HashPassword(passwd));
    task.action = [this, requestId, phone, pass] {
        worker_->TryLogin(requestId, phone, pass);
    };

    worker_->queue.push(task);
}

void db::DBManager::TryLogout(quint64 requestId, unsigned userId)
{
    Task task;
    task.requestId = requestId;
    task.action = [this, userId] {
        worker_->TryLogout(userId);
    };

    worker_->queue.push(task);
}

void db::DBManager::AddToHistory(quint64 requestId, unsigned userId, int added, QString idCode)
{
    Task task;
    task.requestId = requestId;
    task.action = [this, userId, added, idCode] {
        worker_->AddToHistory(userId, added, idCode);
    };

    worker_->queue.push(task);
}

void db::DBManager::AddUser(quint64 requestId, QString phone, QString passwd, unsigned bonus)
{
    Task task;
    task.requestId = requestId;
    task.action = [this, requestId, phone, passwd, bonus] {
        worker_->AddUser(requestId, phone, passwd, bonus);
    };

    worker_->queue.push(task);
}

void db::DBManager::Pulse(quint64 requestId, unsigned userId)
{
    Task task;
    task.requestId = requestId;
    task.action = [this, requestId, userId] {
        worker_->Pulse(requestId, userId);
    };

    worker_->queue.push(task);
}

void db::DBManager::GetUserHistory(quint64 requestId, unsigned userId)
{
    Task task;
    task.requestId = requestId;
    task.action = [this, requestId, userId] {
        worker_->GetUserHistory(requestId, userId);
    };

    worker_->queue.push(task);
}

void db::DBManager::WriteNewBalance(quint64 requestId, unsigned userId, unsigned newBalance, QString idCode)
{
    Task task;
    task.requestId = requestId;
    task.action = [this, userId, newBalance, idCode] {
        worker_->WriteNewBalance(userId, newBalance, idCode);
    };

    worker_->queue.push(task);
}

void db::DBManager::ValidateIdCode(quint64 requestId, QString code)
{
    Task task;
    task.requestId = requestId;
    task.action = [this, requestId, code] {
        worker_->ValidateIdCode(requestId, code);
    };

    worker_->queue.push(task);
}

void db::DBManager::CheckBlockStatus(quint64 requestId, QString code)
{
    Task task;
    task.requestId = requestId;
    task.action = [this, requestId, code] {
        worker_->CheckBlockStatus(requestId, code);
    };

    worker_->queue.push(task);
}

void db::DBManager::LoadTerminalSettings(quint64 requestId)
{
    Task task;
    task.requestId = requestId;
    task.action = [this, requestId] {
        worker_->LoadTerminalSettings(requestId);
    };

    worker_->queue.push(task);
}

void db::DBManager::SaveTerminalSettings(quint64 requestId, QVariantMap settings)
{
    Task task;
    task.requestId = requestId;
    task.action = [this, requestId, settings] {
        worker_->SaveTerminalSettings(requestId, settings);
    };

    worker_->queue.push(task);
}

void db::DBManager::AddRevenueLog(int amount, QString paymentType, unsigned userId, QString idCode)
{
    Task task;
    task.requestId = 0;
    task.action = [this, amount, paymentType, userId, idCode] {
        worker_->AddRevenueLog(amount, paymentType, userId, idCode);
    };

    worker_->queue.push(task);
}

void db::DBManager::ReportPlcCounters(QString idCode, quint32 sessionId,
                                      quint16 advance, quint16 sessionBalance, quint16 discount,
                                      quint32 cashbox, quint32 cashDay, quint32 cashlessDay,
                                      quint32 cashTotal, quint32 cashlessTotal)
{
    Task task;
    task.requestId = 0;
    task.action = [this, idCode, sessionId, advance, sessionBalance, discount,
                   cashbox, cashDay, cashlessDay, cashTotal, cashlessTotal] {
        worker_->ReportPlcCounters(idCode, sessionId, advance, sessionBalance, discount,
                                   cashbox, cashDay, cashlessDay, cashTotal, cashlessTotal);
    };

    worker_->queue.push(task);
}

void db::DBManager::CancelTask(quint64 requestId)
{
    worker_->queue.removeIf([=](const Task& t) { return t.requestId == requestId; });
}

void db::DBManager::CancelAllInSet(QSet<quint64> idSet)
{
    worker_->queue.removeIf([=](const Task& t) { return idSet.find(t.requestId) != idSet.end(); });
}

#include "engine.h"
#include "DBManager.h"

#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSerialPortInfo>
#include <QStringList>

#define LOG_DEBUG 1

#ifndef APP_VERSION
#define APP_VERSION "1.1.0"
#endif

QString shop_id_str;
unsigned bonus = 0;

Engine::Engine(QString appdir, QObject* parent)
    : QObject(parent)
{
    Engine::appdir = appdir;

    LoadIdentity();

    modbusController = new ModbusController();

    timer = new QTimer();
    delayTimer = new QTimer();
    reconnectTimer = new QTimer();
    initTimer = new QTimer();
    heartBeat = new QTimer();
    elapsedTimer = new QElapsedTimer();
    elapsedTimerSession = new QElapsedTimer();
    // timeoutErrorTimer = new QTimer();

    dbManager = new db::DBManager(this);

    // Заводские маски кнопок (v1.2.24). Сразу после старта они заменятся
    // значениями из БД (terminal_settings) — в т.ч. заданными боссом в админке.
    m_buttonMasks.insert("btn1", 0x1);
    m_buttonMasks.insert("btn2", 0x2);
    m_buttonMasks.insert("btn3", 0x4);
    m_buttonMasks.insert("btn4", 0x8);
    m_buttonMasks.insert("btn5", 0xC);
    m_buttonMasks.insert("btn6", 0x8000);
    m_buttonMasks.insert("btn7", 0x4000);
    // ЗАВОДСКИЕ ЗНАЧЕНИЯ = рабочая конфигурация, подобранная боссом
    // на тестовом стенде 654321 (зафиксировано 03.12.2026). НЕ МЕНЯТЬ
    // без явной команды: они же лежат в БД terminal_settings, поэтому
    // терминал стартует одинаково и с БД, и без связи с ней.
    m_buttonMasks.insert("btn8", 0x20);   // ПЕНА БЕЛАЯ
    m_buttonMasks.insert("btn9", 0x10);   // АКТИВНАЯ ХИМИЯ
    m_buttonMasks.insert("btn10", 0x40);  // ВОСК
    m_buttonMasks.insert("btn_pause", 0x80);
    m_buttonMasks.insert("btn_gates", 0x2000);

    QObject::connect(dbManager, &db::DBManager::PulseResult, this, &Engine::OnPulseResultDB, Qt::QueuedConnection);
    QObject::connect(dbManager, &db::DBManager::AddUserResult, this, &Engine::OnAddUserResultDB, Qt::QueuedConnection);
    QObject::connect(dbManager, &db::DBManager::TryLoginResult, this, &Engine::OnTryLoginResultDB, Qt::QueuedConnection);
    QObject::connect(dbManager, &db::DBManager::GetUserHistoryResult, this, &Engine::OnGetUserHistoryResultDB, Qt::QueuedConnection);
    QObject::connect(dbManager, &db::DBManager::ValidateIdCodeResult, this, &Engine::OnValidateIdCodeResultDB, Qt::QueuedConnection);
    QObject::connect(dbManager, &db::DBManager::BlockStatusResult, this, &Engine::OnBlockStatusResultDB, Qt::QueuedConnection);
    QObject::connect(dbManager, &db::DBManager::TerminalSettingsResult, this, &Engine::OnTerminalSettingsResultDB, Qt::QueuedConnection);
    QObject::connect(dbManager, &db::DBManager::TerminalSettingsSaved, this, &Engine::OnTerminalSettingsSavedDB, Qt::QueuedConnection);

    // Грузим настройки интерфейса/тарифов из БД сразу при старте:
    // задача встанет в очередь после EnsureRemoteSchema и применится, как
    // только появится связь (дефолты — из ui.json, пока БД не ответила).
    adminReloadSettings();

    timer->setInterval(10);
    reconnectTimer->setInterval(30000);
    initTimer->setInterval(initialization_timeout);
    // timeoutErrorTimer->setInterval(error_timeout);

    connect(timer, &QTimer::timeout, this, &Engine::tEvent);
    connect(delayTimer, &QTimer::timeout, this, &Engine::delayTimerSlot);
    connect(reconnectTimer, &QTimer::timeout, this, &Engine::reconnectTimerSlot);
    connect(initTimer, &QTimer::timeout, this, &Engine::initTimerSlot);
    // connect(timeoutErrorTimer, &QTimer::timeout, this, &Engine::timeoutErrorSlot);
    connect(this, &Engine::tryLogin, this, &Engine::OnTryLogin);
    connect(this, &Engine::tryRegister, this, &Engine::OnTryRegister);
    connect(this, &Engine::logout, this, &Engine::LogoutUser);
    connect(this, &Engine::successPay, this, &Engine::onSuccessPay);

    connect(heartBeat, &QTimer::timeout, this, &Engine::sendHeartbeat);
    heartBeat->start(1000);
}

Engine::~Engine()
{
    delete modbusController;
}

void Engine::onSuccessPay(int value)
{
    // ждём подтверждения от ПЛК: когда регистр баланса вырастет ровно на value —
    // запишем в revenue_log как СБП-пополнение
    pendingSbpAmount_ = value;
    pendingSbpTime_ = QDateTime::currentDateTime();

    if (currentUser_.has_value()) {
        dbManager->AddToHistory(requestTracker_.nextId(), currentUser_->userId, value, idCode_);
    }

    newBalance = balance() + value;
    reset_balance = true;
    add_balance = true;
    emit showSession(0);
    showSessionMessage(false, QString::fromUtf8("Баланс пополнен."));
}

void Engine::networkLogout()
{
    LogoutUser();
    loadingHidden();
    showWaiting(true);
    showSessionMessage(true, QString::fromUtf8("Разорвано соединение. Совершен выход из аккаунта."));
}

void Engine::sendHeartbeat()
{
    // Счётчики ПЛК (поступления) — раз в ~10 секунд. Отправка в админку
    // внутри throttled: при изменении или раз в минуту.
    if (++paymentPollCounter_ >= 10) {
        paymentPollCounter_ = 0;
        pollPaymentCounters();
    }

    // Настройки кнопок/тарифов из админки подхватываем сами раз в ~30 секунд:
    // боссу не нужно перезапускать терминал после правки в админ-панели.
    if (++settingsPollCounter_ >= 30) {
        settingsPollCounter_ = 0;
        adminReloadSettings();
    }

    // дистанционная блокировка поста/мойки: проверяем раз в ~15 секунд
    if (hasIdCode_ && ++blockCheckCounter_ >= 15) {
        blockCheckCounter_ = 0;
        auto requestId = requestTracker_.nextId();
        activeRequests_.insert(requestId);
        dbManager->CheckBlockStatus(requestId, idCode_);
    }

    if (lastBeat.secsTo(QTime::currentTime()) > 10) {
        networkLogout();
        lastBeat = QTime::currentTime();
        return;
    }

    if (currentUser_.has_value()) {
        auto requestId = requestTracker_.nextId();
        activeRequests_.insert(requestId);
        dbManager->Pulse(requestId, currentUser_->userId);
    } else {
        lastBeat = QTime::currentTime();
    }
}

void Engine::OnPulseResultDB(quint64 qId, db::QueryStatus result)
{
    if (activeRequests_.find(qId) != activeRequests_.end()) {
        activeRequests_.remove(qId);

        if (result == db::QueryStatus::Success) {
            lastBeat = QTime::currentTime();
        }
    }
}

void Engine::submitIdCode(const QString& code)
{
    QString trimmed = code.trimmed();
    if (trimmed.isEmpty()) {
        emit showSessionMessage(true, QString::fromUtf8("Введите ID код."));
        return;
    }

    pendingIdCode_ = trimmed;

    auto requestId = requestTracker_.nextId();
    activeRequests_.insert(requestId);
    WaitDBAnswer(requestId);
    dbManager->ValidateIdCode(requestId, trimmed);
}

void Engine::OnValidateIdCodeResultDB(quint64 qId, db::QueryStatus status, bool blocked)
{
    if (activeRequests_.find(qId) == activeRequests_.end())
        return;

    activeRequests_.remove(qId);

    if (waitId_.has_value() && *waitId_ == qId) {
        waitId_.reset();
        emit loadingHidden();
    }

    switch (status) {
    case db::QueryStatus::Success: {
        if (blocked) {
            emit showSessionMessage(true, QString::fromUtf8("Этот пост заблокирован. Обратитесь к администратору."));
            break;
        }

        idCode_ = pendingIdCode_;
        hasIdCode_ = true;
        SaveIdentity();
        emit idCodeChanged();
        emit showSessionMessage(false, QString::fromUtf8("ID код принят."));
        emit showWaiting(true);
        emit showSession(0);
        break;
    }
    case db::QueryStatus::NotFound: {
        emit showSessionMessage(true, QString::fromUtf8("Неизвестный ID код. Проверьте ввод."));
        break;
    }
    case db::QueryStatus::DbError: {
        emit showSessionMessage(true, QString::fromUtf8("Нет подключения к сети. Попробуйте позже."));
        break;
    }
    default:
        break;
    }
}

void Engine::OnBlockStatusResultDB(quint64 qId, bool blocked)
{
    if (activeRequests_.find(qId) != activeRequests_.end())
        activeRequests_.remove(qId);

    if (blocked == m_isBlocked)
        return;

    m_isBlocked = blocked;
    emit blockedChanged();

    if (blocked) {
        LogoutUser();
        emit showBlockedPage(true);
    } else {
        emit showBlockedPage(false);
        emit showWaiting(true);
        emit showSession(0);
    }
}

void Engine::initEvent()
{
    en::ConfigManager::s_modbus_config modbus_config;
    state = States::Initialization;
    errorPageShown_ = false;
    emit showInitialization(0);

    QJsonObject ui_config;
    ui_config = en::ConfigManager::readUIConfig(appdir + FILE_PATH_UI_CONFIG, &error);
    if (error) {
        errorEvent();
        return;
    }

    slide_change_timeout = ui_config.value("SlideChangeTimeout").toInt();
    init_slide_change_mult = ui_config.value("InitSlideChangeMult").toInt();
    button_timeout = ui_config.value("ButtonTimeout").toInt();

    m_cleanerRate = ui_config.value("cleanerRate").toString();
    m_dryingRate = ui_config.value("dryingRate").toString();
    m_waterRate = ui_config.value("waterRate").toString();
    m_chemistryRate = ui_config.value("chemistryRate").toString();
    m_foamRate = ui_config.value("foamRate").toString();
    m_waxRate = ui_config.value("waxRate").toString();
    m_pauseRate = ui_config.value("pauseRate").toString();
    shop_id_str = ui_config.value("shopId").toString();
    bonus = ui_config.value("bonus").toInt();

    emit setUIConfig(ui_config);

    qInfo() << "identity: hasIdCode" << hasIdCode_ << "id" << idCode_;

    // пост не активирован ID кодом — показываем экран активации
    if (!hasIdCode_) {
        emit showIdSetup();
    }
    //=========================================

    // emit showSessionLocal();
    // return;

    //=========================================
    // Modbus device configuring
    modbus_config = en::ConfigManager::readModbusConfig(appdir + FILE_PATH_MODBUS_CONFIG, &error);
    if (error) {
        qWarning() << "modbus config error:" << error;
        errorEvent();
        return;
    }

    // Для диагностики: какие COM-порты реально видит система
    QStringList ports;
    {
        const auto infos = QSerialPortInfo::availablePorts();
        for (const QSerialPortInfo& info : infos)
            ports << info.portName();
        qInfo() << "modbus port:" << modbus_config.PortName
                << "| available ports:" << (ports.isEmpty() ? QString("<none>") : ports.join(", "));
    }

    // enable initialization timer
    if (!initTimer->isActive()) {
        initTimer->start();
    }

    // Устройство Modbus создаём ДО первого опроса таймера: иначе при работе
    // без ПЛК tEvent() обращается к null-указателю и приложение падает.
    error = modbusController->create();
    if (error)
        qWarning() << "modbus create failed:" << error;

    // Порта нет в системе (тест на ПК/Parallels): вместо реального ПЛК
    // включаем симуляцию — весь интерфейс работает, но оплата не списывает деньги.
    bool portExists = false;
    for (const QString& p : ports) {
        if (p.compare(modbus_config.PortName, Qt::CaseInsensitive) == 0) {
            portExists = true;
            break;
        }
    }

    if (!portExists) {
        // ПЛК нет: уходим в офлайн-режим (баннер «НЕТ СВЯЗИ С ОБОРУДОВАНИЕМ»,
        // оплата заблокирована), без всяких симуляций.
        qWarning() << "modbus port" << modbus_config.PortName << "is not present — offline mode";
        error = Errors::No;
        timer->start();
        scheduleOfflineFallback();
        return;
    }

    error = modbusController->connect(modbus_config.PortName, modbus_config.Parity,
        modbus_config.BaudRate, modbus_config.DataBits,
        modbus_config.StopBits, modbus_config.ServerAddress,
        modbus_config.Timeout);

    qInfo() << "modbus connect result:" << error
            << "| connected:" << modbusController->isConnected();

    if (error)
        scheduleOfflineFallback();

    timer->start();

    //=========================================
}

// ПЛК недоступен (нет COM-порта, нет питания, обрыв) — не держим терминал
// на заставке «ИНИЦИАЛИЗАЦИЯ»: через несколько секунд показываем рабочий экран
// ожидания с предупреждением. Переподключение продолжаем в фоне.
void Engine::scheduleOfflineFallback()
{
    QTimer::singleShot(5000, this, [this]() {
        if (modbusController->isConnected())
            return;
        if (state != States::Initialization)
            return;
        enterOfflineMode();
    });
}

void Engine::enterOfflineMode()
{
    if (offlineMode_)
        return;

    qWarning() << "PLC is not available — entering offline mode (no wash controller)";
    offlineMode_ = true;
    emit plcOfflineChanged();

    // пока без контроллера — пробуем переподключиться почаще
    reconnectTimer->setInterval(10000);

    initTimer->stop();
    elapsedTimer->invalidate();
    state = States::Waiting;

    // Если пост ещё не активирован — оставляем экран ввода ID кода,
    // иначе показываем рабочий экран ожидания.
    if (hasIdCode_) {
        emit showWaiting(true);
        emit showSession(0);
        emit showSessionMessage(true, QString::fromUtf8(
            "Нет связи с оборудованием мойки. Оплата временно недоступна."));
    } else {
        emit showSessionMessage(true, QString::fromUtf8(
            "Нет связи с оборудованием мойки."));
    }
}

//==========================================
// Event States
void Engine::errorEvent()
{
    // Терминал уже работает без контроллера: экран ошибки не показываем,
    // иначе он перекрывает рабочий интерфейс каждые 10 мс.
    // Переподключение пробуем раз в 30 секунд.
    if (offlineMode_) {
        if (reconnectTimer->isActive())
            return;

        reconnectTimer->start();
        int retry = modbusController->create();
        if (!retry)
            retry = modbusController->connect();

        qInfo() << "PLC reconnect attempt:" << retry;

        if (!retry && modbusController->isConnected()) {
            qInfo() << "PLC is back — leaving offline mode";
            offlineMode_ = false;
            errorPageShown_ = false;
            error = Errors::No;
            emit plcOfflineChanged();
            elapsedTimer->invalidate();
            state = States::Initialization;
            emit showWaiting(true);
        }
        return;
    }

    if (!initTimer->isActive() && !errorPageShown_) {
        errorPageShown_ = true;
        emit showError(error);
    }

    switch (error) {
    case Errors::MCTimeout:
        if (!reconnectTimer->isActive()) {
            reconnectTimer->start();
            error = modbusController->create();
            if (error)
                break;
            error = modbusController->connect();
        }
        break;
    case Errors::MCConnectionLost:
        error = modbusController->connect();
        break;
    case Errors::MCConnect:
        error = modbusController->create();
        if (error)
            break;

        error = modbusController->connect();
        break;
    case Errors::MCCreateDevice:
        error = modbusController->create();
        if (error)
            break;

        error = modbusController->connect();
        break;
    default:
        error = Errors::No;
        break;
    }
}

int Engine::waitingEvent()
{
    int error = Errors::No;
    ModbusController::s_session session;
    session = modbusController->readInSession();
    error = modbusController->getError();
    if (error)
        return error;

    setBalance(session.balance);
    setTime(QString::number(session.minute).rightJustified(2, '0') + ":" + QString::number(session.seconds).rightJustified(2, '0'));

    if (m_isBlocked)
        return modbusController->writeButtons(0x80); // пауза: пост заблокирован дистанционно

    // Ворота: держим настроенный бит (по умолчанию 13 / 0x2000) ~1 с.
    // ПР200 открывает ворота по переднему фронту и сам формирует импульс DO8 1 с.
    if (gateHold && gateTimer.elapsed() > 1000)
        gateHold = false;

    error = modbusController->writeButtons(128 | BalanceRoutine() | (gateHold ? m_gateMask : 0x0000));
    return error;
}

int Engine::sessionEvent()
{
    int error = Errors::No;
    ModbusController::s_session session;
    session = modbusController->readInSession();
    error = modbusController->getError();
    if (error)
        return error;

    setBalance(session.balance);
    setTime(QString::number(session.minute).rightJustified(2, '0') + ":" + QString::number(session.seconds).rightJustified(2, '0'));

    if (m_isBlocked)
        return modbusController->writeButtons(0x80); // пауза: пост заблокирован дистанционно

    if (pbuttons & 0x80)
        setPauseTime(QString::number(session.pause_minute).rightJustified(2, '0') + ":" + QString::number(session.pause_seconds).rightJustified(2, '0'));

    // Ворота: держим настроенный бит ~1 с, затем ПРИНУДИТЕЛЬНО снимаем его
    // чистой записью pbuttons. Иначе ПЛК возвращает бит в рег.1, ветка
    // «pbuttons != session.buttons» через 5 с записывает его обратно —
    // бит «залипает», и повторное нажатие ворот не даёт фронта.
    if (gateHold && gateTimer.elapsed() > 1000) {
        gateHold = false;
        write_buttons = true;
    }
    const quint16 gateBit = (gateHold ? m_gateMask : 0x0000);

    // === v1.2.26: КОМАНДА УХОДИТ В ПЛК МГНОВЕННО ===
    // Раньше запись в рег.0 стояла ПОСЛЕ ожидания slide_change_timeout
    // (1 секунда): нажатие доходило до контроллера в среднем через 0.5 с,
    // а всё это время в рег.0 висел бит ПАУЗЫ из waitingEvent(). Отсюда
    // «программы включаются через паузу» и «паузы между переключениями».
    // Теперь запись выполняется в первом же тике tEvent (10 мс) и не зависит
    // ни от какого таймера. Маски кнопок и протокол ПЛК не изменены.
    if (write_buttons) {
        elapsedTimer->start();          // ждём подтверждения из рег.1
        write_buttons = false;
        error = modbusController->writeButtons(pbuttons | BalanceRoutine() | gateBit);
        if (error)
            return error;
    }

    // Сверка с ПЛК и служебные счётчики — прежний каденц 1 с. Команда уже
    // отправлена выше, поэтому это ожидание больше не влияет на отклик UI.
    if (elapsedTimerSession->isValid()) {
        if (elapsedTimerSession->elapsed() < slide_change_timeout)
            return error;

        elapsedTimerSession->invalidate();
    }

    if ((pbuttons == 0) && (session.buttons != 0)) {
        emit setPressedButtons(session.buttons);
    } else if (pbuttons != session.buttons) {
        // Таймер подтверждения мог быть ещё не запущен (ПЛК сам изменил
        // рег.1) — не читаем elapsed() у невалидного QElapsedTimer.
        if (!elapsedTimer->isValid())
            elapsedTimer->start();
        else if (elapsedTimer->elapsed() > button_timeout) {
            elapsedTimer->invalidate();
            error = modbusController->writeButtons(session.buttons | BalanceRoutine() | gateBit);
            emit setPressedButtons(session.buttons);
        }
    } else if (pbuttons == session.buttons) {
        elapsedTimer->invalidate();
        emit setPressedButtons(session.buttons);
    }

    if (is_session_init <= 0) {
        setIsPauseFree(session.ispause_free);
    } else {
        is_session_init--;
    }

    elapsedTimerSession->start();

    return error;
}

// Transitions
int Engine::sessionTransition()
{
    int error = Errors::No;
    // todo optimize s_session
    ModbusController::s_session session;
    session = modbusController->readInSession();
    error = modbusController->getError();
    if (error)
        return error;

    setBalance(session.balance);
    setTime(QString::number(session.minute).rightJustified(2, '0') + ":" + QString::number(session.seconds).rightJustified(2, '0'));
    setPauseTime(QString::number(session.pause_minute).rightJustified(2, '0') + ":" + QString::number(session.pause_seconds).rightJustified(2, '0'));

    setIsPauseFree(true);
    emit setPressedButtons(0x80);
    is_session_init = init_slide_change_mult;
    elapsedTimerSession->start();

    return error;
}

void Engine::showSessionLocal()
{
    emit showSession(last_session_state);
}

void Engine::cppSetButtons(int buttons)
{
    write_buttons = true;
    pbuttons = buttons;
}

void Engine::cppClerButtonStateWallet()
{
    modbusController->clearButtonState(REG_CMD1_TPANEL, 0x600);
}

void Engine::tEvent()
{
    ModbusController::s_status status;

    if (!error || error == Errors::MCPLC || error == Errors::MCTimeout) {
        status = modbusController->readStatus();
        error = 0;
        // флаг банковского терминала (REG_BANK_DEPOSIT != 0) — нужна для
        // классификации оплат в revenue_log
        lastBankDeposit_ = status.bank;
        if ((state == States::Initialization) && !status.pingerror) {
            // Пост не активирован ID кодом — экран ввода кода важнее заставки.
            // Раньше здесь безусловно уходил showInitialization(1), и он
            // перекрывал экран активации через ~10 мс после старта.
            if (!hasIdCode_) {
                initTimer->stop();
                elapsedTimer->invalidate();
                state = States::Waiting;
                emit showIdSetup();
                return;
            }

            if (!elapsedTimer->isValid()) {
                emit showInitialization(1);
                elapsedTimer->start();
            }

            if (elapsedTimer->elapsed() > 500) {
                initTimer->stop();
                elapsedTimer->invalidate();
                state = setState(status);
                stateTransition(state, status);
            } else if (elapsedTimer->elapsed() > 250)
                emit showInitialization(2);
        }

        last_error = error;
    }

    if (modbusController->isConnected() && !error && (state != States::Initialization)) {
        // v1.2.26: переход состояния вызываем ТОЛЬКО при реальной смене
        // Waiting <-> Session. Раньше он срабатывал на любое изменение
        // status.raw — в том числе когда ПЛК подтверждал включение программы
        // (биты 14/15 фоамы меняют старший байт рег.1). sessionTransition()
        // при этом заново выставлял подсветку «ПАУЗА» и перезапускал
        // 1-секундный slide_change_timeout: переключение программ выглядело
        // как пауза ~0.5 с и мигание кнопки ПАУЗА. Маски кнопок не меняем.
        const int newState = setState(status);
        const bool stateChanged = (newState != state);
        state = newState;
        if (stateChanged)
            error = stateTransition(state, status);

        if (!error)
            error = stateEvent(state);
    } else {
        errorEvent();
    }
}

int Engine::setState(ModbusController::s_status status)
{
    int state = States::Waiting;
    if (status.session) {
        state = States::Session;
    }

    return state;
}

int Engine::stateTransition(int state, ModbusController::s_status status)
{
    int error = Errors::No;
    switch (state) {
    case States::Waiting:
        emit showWaiting(true);
        // без ID кода остаёмся на экране активации, иначе state machine
        // перекроет его рабочим экраном через ~0.5 с после старта
        if (hasIdCode_)
            emit showSession(0);
        else
            emit showIdSetup();
        break;
    case States::Session:
        error = sessionTransition();
        last_session_state = status.session;
        emit showWaiting(false);
        break;
    }

    return error;
}

int Engine::stateEvent(int state)
{
    int error = 0;

    switch (state) {
        case States::Session:
            error = sessionEvent();
            break;
        case States::Waiting:
            error = waitingEvent();
            break;
    }

    return error;
}

void Engine::delayTimerSlot()
{
    delayTimer->stop();
    timer->start();
}

void Engine::reconnectTimerSlot()
{
    reconnectTimer->stop();
}

void Engine::initTimerSlot()
{
    initTimer->stop();
}

void Engine::OnTryLogin(QString phone, QString passwd)
{
    auto requestId = requestTracker_.nextId();
    activeRequests_.insert(requestId);
    WaitDBAnswer(requestId);
    dbManager->TryLogin(requestId, phone, passwd);
}

void Engine::OnTryLoginResultDB(quint64 qId, db::QueryStatus status, std::optional<db::UserData> uData)
{
    if (activeRequests_.find(qId) != activeRequests_.end()) {
        activeRequests_.remove(qId);

        if (waitId_.has_value() && *waitId_ == qId) {
            waitId_.reset();
            emit loadingHidden();
        }

        switch (status) {
        case db::QueryStatus::DbError: {
            emit showLoginMessage(true, QString::fromUtf8("Отсутствует подключение к сети. Попробуйте позже."));
            break;
        }
        case db::QueryStatus::NotFound: {
            emit showLoginMessage(true, QString::fromUtf8("Неверный логин или пароль."));
            break;
        }
        case db::QueryStatus::Duplicate: {
            emit showLoginMessage(true, QString::fromUtf8("Пользователь уже активен на другом боксе."));
            break;
        }
        case db::QueryStatus::AdminSuccess: {
            // Вход по админ-номеру: открываем админ-панель, ЛК не трогаем.
            emit loadingHidden();
            emit showAdmin();
            break;
        }
        case db::QueryStatus::Success: {
            currentUser_ = uData;
            lastBeat = QTime::currentTime();

            // FIX: баланс из БД — источник истины. Ранее складывался с кэшем
            // терминала (currentUser_->balance + balance()), из-за чего при
            // каждом входе в ЛК баланс удваивался (3250 → 6500).
            newBalance = currentUser_->balance;
            reset_balance = true;
            add_balance = true;

            emit showWaiting(newBalance == 0);
            emit showSession(0);
            emit currentUserChanged();
            break;
        }
        }
    }
}

void Engine::OnGetUserHistoryResultDB(quint64 qId, db::QueryStatus status, QVector<db::historyElem> history)
{
    if (activeRequests_.find(qId) != activeRequests_.end()) {
        activeRequests_.remove(qId);

        if (waitId_.has_value() && *waitId_ == qId) {
            waitId_.reset();
            emit loadingHidden();
        }

        switch (status) {
        case db::QueryStatus::DbError: {
            emit showSessionMessage(true, QString::fromUtf8("Отсутствует подключение к сети. Попробуйте позже."));
            break;
        }
        case db::QueryStatus::Success: {
            QVariantList list;
            for (const auto& elem : history) {
                QVariant var;
                var.setValue(elem);
                list.append(var);
            }

            emit showHistory(list);
            break;
        }
        }
    }
}

void Engine::OnTryRegister(QString phone, QString passwd)
{
    QDateTime now = QDateTime::currentDateTime();

    if (lastRegistrationTime_.isValid() && lastRegistrationTime_.secsTo(now) < registrationCooldownSec_) {
        emit showRegisterMessage(true, QString::fromUtf8("Регистрация недоступна. Попробуйте позже."));
        return;
    }

    auto requestId = requestTracker_.nextId();
    activeRequests_.insert(requestId);
    WaitDBAnswer(requestId);
    dbManager->AddUser(requestId, phone, db::DBManager::HashPassword(passwd), bonus);
}

void Engine::OnAddUserResultDB(quint64 qId, db::QueryStatus status)
{
    if (activeRequests_.find(qId) != activeRequests_.end()) {
        activeRequests_.remove(qId);

        if (waitId_.has_value() && *waitId_ == qId) {
            waitId_.reset();
            emit loadingHidden();
        }

        switch (status) {
        case db::QueryStatus::Success: {
            lastRegistrationTime_ = QDateTime::currentDateTime();
            emit showLogin();
            emit showLoginMessage(false, QString::fromUtf8("Успешная регистрация."));
            break;
        }
        case db::QueryStatus::DbError: {
            emit showRegisterMessage(true, QString::fromUtf8("Отсутствует подключение к сети. Попробуйте позже."));
            break;
        }
        case db::QueryStatus::Duplicate: {
            emit showRegisterMessage(true, QString::fromUtf8("Уже существует пользователь с таким номером телефона."));
            break;
        }
        }
    }
}

void Engine::LogoutUser()
{
    if (currentUser_.has_value()) {
        unsigned id = currentUser_->userId;
        currentUser_.reset();
        dbManager->TryLogout(requestTracker_.nextId(), id);
        emit currentUserChanged();
        reset_balance = true;
    }

    dbManager->CancelAllInSet(activeRequests_);
    activeRequests_.clear();
}

void Engine::WaitDBAnswer(quint64 qId)
{
    waitId_ = qId;
    emit loadingShown();
}

void Engine::StopWaitAnswer(quint64 qId)
{
    activeRequests_.remove(*waitId_);
    dbManager->CancelTask(qId);
}

quint16 Engine::BalanceRoutine()
{
    if (reset_balance) {
        if (error == Errors::No) {
            return (1 << 9);
        } else {
            errorEvent();
        }
    } else if (add_balance) {
        error = modbusController->writeNewBalance(newBalance);
        if (error == Errors::No) {
            return (1 << 8);
        } else {
            errorEvent();
        }
    }

    return 0;
}

// ==========================================================
// Учёт выручки: классифицируем рост баланса от ПЛК и пишем
// строку в revenue_log (наличные / карта / СБП).
// Гость (нет входа в ЛК) сохраняется с user_id NULL.
// ==========================================================
void Engine::LogRevenueDelta(int delta)
{
    if (m_manualWash) // ручная мойка персонала — выручкой не является
        return;
    if (delta <= 0 || offlineMode_ || state == States::Initialization)
        return;

    QString type;
    const unsigned userId = currentUser_.has_value() ? currentUser_->userId : 0;

    if (add_balance) {
        // Терминал сам записывает новый баланс. Если размер совпал с ожидаемым
        // СБП-платежом — это пополнение через СБП; иначе восстановление баланса
        // из БД при входе в ЛК, выручкой оно не является.
        const bool freshSbp = pendingSbpTime_.isValid()
            && pendingSbpTime_.secsTo(QDateTime::currentDateTime()) < 120;

        if (pendingSbpAmount_ > 0 && freshSbp && delta == pendingSbpAmount_) {
            type = "sbp";
            pendingSbpAmount_ = 0;
            pendingSbpTime_ = QDateTime();
        } else {
            return;
        }
    } else if (reset_balance) {
        // служебный сброс баланса — не оплата
        return;
    } else if (lastBankDeposit_) {
        type = "card"; // банковский терминал: ПЛК поднял REG_BANK_DEPOSIT
    } else {
        type = "cash"; // купюроприёмник/монетник через ПЛК
    }

    qInfo() << "revenue:" << type << delta << "terminal:" << idCode_ << "user:" << userId;
    dbManager->AddRevenueLog(delta, type, userId, idCode_);

    // Анимация «денежный дождь» только на реальное пополнение от 1000 ₽.
    // Сюда уже не попадают стартовый sync, ручная мойка и служебные сбросы.
    if (delta >= 1000)
        emit moneyRain(delta);
}

// ==========================================================
// Платёжные счётчики ПЛК (регистры 512..550).
// Раз в 10 с читаем снимок; в админку отправляем при изменении
// или раз в минуту. Это «все поступления» по железу: наличные
// и безнал за сутки и всего + сумма в кассе автомата.
// ==========================================================
void Engine::pollPaymentCounters()
{
    if (offlineMode_ || m_manualWash)
        return;
    if (!modbusController->isConnected())
        return;

    ModbusController::s_payments p = modbusController->readPayments();
    if (!p.valid)
        return; // ПЛК ещё не публикует счётчики — не затираем данные нулями

    // Сумма в кассе автомата — для будущей инкассации/отображения.
    setColcash(int(p.cashbox));

    const bool changed = !paymentsSeenOnce_
        || p.cashTotal != lastCashTotal_
        || p.cashlessTotal != lastCashlessTotal_
        || p.cashbox != lastCashbox_;

    const bool minuteDue = !lastPaymentsSent_.isValid()
        || lastPaymentsSent_.secsTo(QDateTime::currentDateTime()) >= 60;

    if (!changed && !minuteDue)
        return;

    lastCashTotal_ = p.cashTotal;
    lastCashlessTotal_ = p.cashlessTotal;
    lastCashbox_ = p.cashbox;
    paymentsSeenOnce_ = true;
    lastPaymentsSent_ = QDateTime::currentDateTime();

    qInfo() << "plc counters: cash_day" << p.cashDay << "cashless_day" << p.cashlessDay
            << "cash_total" << p.cashTotal << "cashless_total" << p.cashlessTotal
            << "cashbox" << p.cashbox << "terminal:" << idCode_;

    dbManager->ReportPlcCounters(idCode_, p.sessionId, p.advance, p.sessionBalance,
                                 p.discount, p.cashbox, p.cashDay, p.cashlessDay,
                                 p.cashTotal, p.cashlessTotal);
}

//=========================================
// Properties
int Engine::balance() const
{
    return m_balance;
}

void Engine::setBalance(int balance)
{
    // Ручная мойка: ПЛК списывает с временного баланса, но мы не меняем ни UI,
    // ни БД — при выходе вернём настоящий баланс.
    if (m_manualWash)
        return;

    // === Учёт выручки: дельта баланса от ПЛК ===
    if (firstBalanceSync_) {
        // первое чтение после старта: в регистре может остаться баланс
        // предыдущего клиента — выручкой его не считаем
        firstBalanceSync_ = false;
    } else if (balance > m_balance) {
        LogRevenueDelta(balance - m_balance);
    }

    if (balance == 0) {
        reset_balance = false;
    }

    if (balance == newBalance && !reset_balance) {
        add_balance = false;
    }

    if (m_balance == balance)
        return;

    if (currentUser_.has_value()) {
        auto requestId = requestTracker_.nextId();
        activeRequests_.insert(requestId);
        dbManager->WriteNewBalance(requestId, currentUser_->userId, balance, idCode_);
    }

    m_balance = balance;
    emit balanceChanged(m_balance);
}

QString Engine::time() const
{
    return m_time;
}

void Engine::setTime(QString time)
{
    if (m_time == time)
        return;

    m_time = time;
    emit timeChanged(m_time);
}

QString Engine::pause_time() const
{
    return m_pause_time;
}

void Engine::setPauseTime(QString pause_time)
{
    if (m_pause_time == pause_time)
        return;

    m_pause_time = pause_time;
    emit pauseTimeChanged(m_pause_time);
}

int Engine::discountfix() const
{
    return m_discountfix;
}

void Engine::setDiscountfix(int discountfix)
{
    if (m_discountfix == discountfix)
        return;

    m_discountfix = discountfix;
    emit discountfixChanged(m_discountfix);
}

int Engine::discountacc() const
{
    return m_discountacc;
}

void Engine::setDiscountacc(int discountacc)
{
    if (m_discountacc == discountacc)
        return;

    m_discountacc = discountacc;
    emit discountaccChanged(m_discountacc);
}

int Engine::deposit() const
{
    return m_deposit;
}

void Engine::setDeposit(int deposit)
{
    if (m_deposit == deposit)
        return;

    m_deposit = deposit;
    emit depositChanged(m_deposit);
}

QString Engine::date() const
{
    return m_date;
}

void Engine::setDate(QString date)
{
    if (m_date == date)
        return;

    m_date = date;
    emit dateChanged(m_date);
}

QString Engine::cleanerRate() const
{
    return m_cleanerRate;
}
QString Engine::dryingRate() const
{
    return m_dryingRate;
}
QString Engine::waterRate() const
{
    return m_waterRate;
}
QString Engine::chemistryRate() const
{
    return m_chemistryRate;
}
QString Engine::foamRate() const
{
    return m_foamRate;
}
QString Engine::waxRate() const
{
    return m_waxRate;
}
QString Engine::pauseRate() const
{
    return m_pauseRate;
}

int Engine::colbalance() const
{
    return m_colbalance;
}

void Engine::setColbalance(int colbalance)
{
    if (m_colbalance == colbalance)
        return;

    m_colbalance = colbalance;
    emit colbalanceChanged(m_colbalance);
}

int Engine::colcash() const
{
    return m_colcash;
}

void Engine::setColcash(int colcash)
{
    if (m_colcash == colcash)
        return;

    m_colcash = colcash;
    emit colcashChanged(m_colcash);
}

bool Engine::ispause_free() const
{
    return m_ispause_free;
}

bool Engine::hasCurrentUser() const
{
    return currentUser_.has_value();
}

bool Engine::hasIdCode() const
{
    return hasIdCode_;
}

QString Engine::idCode() const
{
    return idCode_;
}

bool Engine::isBlocked() const
{
    return m_isBlocked;
}

bool Engine::plcOffline() const
{
    return offlineMode_;
}

void Engine::requestPayment()
{
    if (offlineMode_) {
        emit showSessionMessage(true, QString::fromUtf8(
            "Нет связи с оборудованием мойки. Оплата временно недоступна."));
        return;
    }

    emit showPSection();
}

QString Engine::appVersion() const
{
    return QString::fromLatin1(APP_VERSION);
}

void Engine::setLanguage(const QString& v)
{
    // Только три поддерживаемых языка; всё остальное игнорируем.
    const QString next = (v == "en" || v == "zh") ? v : QStringLiteral("ru");
    if (m_language == next)
        return;
    m_language = next;
    emit languageChanged();
}

// ============================================================
// Ручная мойка для персонала.
// ПЛК тарифицирует сам: чтобы мойка была бесплатной и без таймера,
// временно записываем в него большой баланс, а при выходе возвращаем
// настоящий. В БД и выручку эти изменения не попадают.
// ============================================================
void Engine::startManualWash()
{
    if (m_manualWash)
        return;
    manualSavedBalance_ = m_balance;
    m_manualWash = true;
    // Не даём BalanceRoutine записать служебный сброс/старый баланс,
    // пока идёт бесплатная мойка.
    reset_balance = false;
    add_balance = false;
    emit manualWashChanged();

    if (modbusController && modbusController->isConnected())
        modbusController->writeNewBalance(60000);

    emit showWaiting(false);
    emit showSession(0);
    qInfo() << "manual wash started, balance kept:" << manualSavedBalance_;
}

void Engine::stopManualWash()
{
    if (!m_manualWash)
        return;
    m_manualWash = false;
    emit manualWashChanged();

    // Возвращаем настоящий баланс в ПЛК тем же путём, что и пополнение:
    // BalanceRoutine дождётся подтверждения из рег.6 и снимет флаг.
    reset_balance = false;
    add_balance = true;
    newBalance = static_cast<quint16>(manualSavedBalance_);
    if (modbusController && modbusController->isConnected())
        modbusController->writeNewBalance(newBalance);

    emit showWaiting(true);
    emit showSession(0);
    qInfo() << "manual wash stopped, balance restored:" << manualSavedBalance_;
}

void Engine::LoadIdentity()
{
    QFile file(appdir + FILE_PATH_ID_CONFIG);
    if (!file.open(QIODevice::ReadOnly)) {
        hasIdCode_ = false;
        return;
    }

    QJsonDocument doc = QJsonDocument::fromJson(file.readAll());
    file.close();

    QString code = doc.object().value("id_code").toString().trimmed();
    if (!code.isEmpty()) {
        idCode_ = code;
        hasIdCode_ = true;
    } else {
        hasIdCode_ = false;
    }
}

void Engine::SaveIdentity()
{
    QJsonObject obj;
    obj.insert("id_code", idCode_);

    QFile file(appdir + FILE_PATH_ID_CONFIG);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        qWarning() << "Failed to save id.json:" << file.errorString();
        return;
    }

    file.write(QJsonDocument(obj).toJson(QJsonDocument::Indented));
    file.close();
}


void Engine::setIsPauseFree(bool ispause_free)
{
    if (m_ispause_free == ispause_free)
        return;

    m_ispause_free = ispause_free;
    emit isPauseFreeChanged(m_ispause_free);
}
//=========================================

// ============================================================
// Админ-панель: дизайн, программы, платежи, тарифы
// ============================================================

QString Engine::designTheme() const { return m_designTheme; }
bool Engine::progTurbo() const { return m_progTurbo; }
bool Engine::progVacuum() const { return m_progVacuum; }
bool Engine::progChemistry() const { return m_progChemistry; }
bool Engine::progWax() const { return m_progWax; }
bool Engine::progFoamPink() const { return m_progFoamPink; }
bool Engine::progFoamYellow() const { return m_progFoamYellow; }
bool Engine::progFoamWhite() const { return m_progFoamWhite; }
bool Engine::payCash() const { return m_payCash; }
bool Engine::paySbp() const { return m_paySbp; }
bool Engine::payCard() const { return m_payCard; }

void Engine::setDesignTheme(QString v)
{
    if (m_designTheme == v)
        return;
    m_designTheme = v;
    emit designThemeChanged();
}

void Engine::setProgTurbo(bool v)
{
    if (m_progTurbo == v) return;
    m_progTurbo = v;
    emit progTurboChanged();
}
void Engine::setProgVacuum(bool v)
{
    if (m_progVacuum == v) return;
    m_progVacuum = v;
    emit progVacuumChanged();
}
void Engine::setProgChemistry(bool v)
{
    if (m_progChemistry == v) return;
    m_progChemistry = v;
    emit progChemistryChanged();
}
void Engine::setProgWax(bool v)
{
    if (m_progWax == v) return;
    m_progWax = v;
    emit progWaxChanged();
}
void Engine::setProgFoamPink(bool v)
{
    if (m_progFoamPink == v) return;
    m_progFoamPink = v;
    emit progFoamPinkChanged();
}
void Engine::setProgFoamYellow(bool v)
{
    if (m_progFoamYellow == v) return;
    m_progFoamYellow = v;
    emit progFoamYellowChanged();
}
void Engine::setProgFoamWhite(bool v)
{
    if (m_progFoamWhite == v) return;
    m_progFoamWhite = v;
    emit progFoamWhiteChanged();
}
void Engine::setPayCash(bool v)
{
    if (m_payCash == v) return;
    m_payCash = v;
    emit payCashChanged();
}
void Engine::setPaySbp(bool v)
{
    if (m_paySbp == v) return;
    m_paySbp = v;
    emit paySbpChanged();
}
void Engine::setPayCard(bool v)
{
    if (m_payCard == v) return;
    m_payCard = v;
    emit payCardChanged();
}

// Сеттеры тарифов (WRITE у Q_PROPERTY) — обновляют прайс на лету
void Engine::setCleanerRate(QString v)
{
    if (m_cleanerRate == v) return;
    m_cleanerRate = v;
    emit cleanerRateChanged();
}
void Engine::setDryingRate(QString v)
{
    if (m_dryingRate == v) return;
    m_dryingRate = v;
    emit dryingRateChanged();
}
void Engine::setWaterRate(QString v)
{
    if (m_waterRate == v) return;
    m_waterRate = v;
    emit waterRateChanged();
}
void Engine::setChemistryRate(QString v)
{
    if (m_chemistryRate == v) return;
    m_chemistryRate = v;
    emit chemistryRateChanged();
}
void Engine::setFoamRate(QString v)
{
    if (m_foamRate == v) return;
    m_foamRate = v;
    emit foamRateChanged();
}
void Engine::setWaxRate(QString v)
{
    if (m_waxRate == v) return;
    m_waxRate = v;
    emit waxRateChanged();
}
void Engine::setPauseRate(QString v)
{
    if (m_pauseRate == v) return;
    m_pauseRate = v;
    emit pauseRateChanged();
}

void Engine::adminReloadSettings()
{
    auto requestId = requestTracker_.nextId();
    activeRequests_.insert(requestId);
    dbManager->LoadTerminalSettings(requestId);
}

void Engine::adminSaveSettings(const QVariantMap& settings)
{
    // Сразу применяем локально (оптимистично), затем сохраняем в БД.
    OnTerminalSettingsResultDB(0, settings);
    auto requestId = requestTracker_.nextId();
    activeRequests_.insert(requestId);
    dbManager->SaveTerminalSettings(requestId, settings);
}

void Engine::OnTerminalSettingsResultDB(quint64 qId, QVariantMap settings)
{
    activeRequests_.remove(qId);

    if (settings.contains("language"))
        setLanguage(settings.value("language").toString());
    if (settings.contains("design"))
        setDesignTheme(settings.value("design").toString());
    if (settings.contains("rate_cleaner"))
        setCleanerRate(settings.value("rate_cleaner").toString());
    if (settings.contains("rate_drying"))
        setDryingRate(settings.value("rate_drying").toString());
    if (settings.contains("rate_water"))
        setWaterRate(settings.value("rate_water").toString());
    if (settings.contains("rate_chemistry"))
        setChemistryRate(settings.value("rate_chemistry").toString());
    if (settings.contains("rate_foam"))
        setFoamRate(settings.value("rate_foam").toString());
    if (settings.contains("rate_wax"))
        setWaxRate(settings.value("rate_wax").toString());
    if (settings.contains("rate_pause"))
        setPauseRate(settings.value("rate_pause").toString());

    setProgTurbo(settings.value("prog_turbo", m_progTurbo ? "1" : "0").toString() == "1");
    setProgVacuum(settings.value("prog_vacuum", m_progVacuum ? "1" : "0").toString() == "1");
    setProgChemistry(settings.value("prog_chemistry", m_progChemistry ? "1" : "0").toString() == "1");
    setProgWax(settings.value("prog_wax", m_progWax ? "1" : "0").toString() == "1");
    setProgFoamPink(settings.value("prog_pink", m_progFoamPink ? "1" : "0").toString() == "1");
    setProgFoamYellow(settings.value("prog_yellow", m_progFoamYellow ? "1" : "0").toString() == "1");
    setProgFoamWhite(settings.value("prog_white", m_progFoamWhite ? "1" : "0").toString() == "1");
    setPayCash(settings.value("pay_cash", m_payCash ? "1" : "0").toString() == "1");
    setPaySbp(settings.value("pay_sbp", m_paySbp ? "1" : "0").toString() == "1");
    setPayCard(settings.value("pay_card", m_payCard ? "1" : "0").toString() == "1");

    // Биты кнопок: из админки (веб или локальная на терминале).
    applyButtonSettings(settings);
}

void Engine::applyButtonSettings(const QVariantMap& settings)
{
    static const QString kKeys[] = {
        QStringLiteral("btn1"), QStringLiteral("btn2"),
        QStringLiteral("btn3"), QStringLiteral("btn4"),
        QStringLiteral("btn5"), QStringLiteral("btn6"),
        QStringLiteral("btn7"), QStringLiteral("btn8"),
        QStringLiteral("btn9"), QStringLiteral("btn10"),
        QStringLiteral("btn_pause"), QStringLiteral("btn_gates")
    };
    QVariantMap next = m_buttonMasks;
    bool changed = false;

    for (const QString& key : kKeys) {
        QString raw;
        // Приоритет: настройка ЭТОГО поста (btn6@654321), затем глобальная.
        if (hasIdCode_ && !idCode_.isEmpty()
            && settings.contains(key + "@" + idCode_)) {
            raw = settings.value(key + "@" + idCode_).toString();
        } else if (settings.contains(key)) {
            raw = settings.value(key).toString();
        } else {
            continue;   // ключа нет в БД — держим текущее/заводское значение
        }
        bool ok = false;
        const uint mask = raw.trimmed().toUInt(&ok, 0);  // "0x4000" -> 16384
        if (!ok || mask > 0xFFFF)
            continue;
        if (next.value(key).toUInt() != mask) {
            next.insert(key, int(mask));
            changed = true;
        }
    }

    if (changed) {
        m_buttonMasks = next;
        emit buttonMasksChanged();   // Session.qml пересчитает все маски
    }
    m_gateMask = quint16(m_buttonMasks.value("btn_gates", 0x2000).toUInt());

    // Маска подтверждения из рег.1: базовые биты 0..7 (в т.ч. пауза 0x80)
    // плюс ВСЕ программные биты из настроек. Бит ворот НЕ включаем — иначе
    // его импульс ПЛК вернёт как «выбранную программу» и собьёт подсветку.
    quint16 confirm = 0x00FF;
    for (auto it = m_buttonMasks.constBegin(); it != m_buttonMasks.constEnd(); ++it) {
        if (it.key() == QStringLiteral("btn_gates"))
            continue;
        confirm |= quint16(it.value().toUInt());
    }
    if (modbusController)
        modbusController->setButtonsMask(confirm);
}

void Engine::OnTerminalSettingsSavedDB(quint64 qId, bool ok)
{
    activeRequests_.remove(qId);
    emit adminSettingsSaved(ok);
}

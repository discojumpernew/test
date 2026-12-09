#include "modbuscontroller.h"

ModbusController::ModbusController(QObject* parent)
    : QObject(parent)
{
    controlMsgTimer = new QTimer();
    error.controlmsg = Errors::MCTimeout;
    error.internal = Errors::No;
    QObject::connect(controlMsgTimer, &QTimer::timeout, this, &ModbusController::controlMsgTimerSlot);
}

ModbusController::~ModbusController()
{
    if (modbusDevice && modbusDevice->state() == QModbusDevice::ConnectedState)
        modbusDevice->disconnect();

    if (modbusDevice)
        modbusDevice->disconnectDevice();

    delete modbusDevice;
}

int ModbusController::create()
{
    error.internal = Errors::No;
    if (modbusDevice) {
        modbusDevice->disconnect();
        delete modbusDevice;
        modbusDevice = nullptr;
    }
    modbusDevice = new QModbusRtuSerialSlave(this);

    if (modbusDevice) {
        QModbusDataUnitMap reg;
        reg.insert(QModbusDataUnit::HoldingRegisters, { QModbusDataUnit::HoldingRegisters, 0, MODBUS_MAP_SIZE });

        modbusDevice->setMap(reg);
        QObject::connect(modbusDevice, &QModbusServer::dataWritten, this, &ModbusController::DebugDataWriten);
    } else {
        error.internal = Errors::MCCreateDevice;
    }

    return error.internal;
}

void ModbusController::DebugDataWriten(QModbusDataUnit::RegisterType table, int address, int size)
{
    QString sdata = "";
    quint16 data;
    for (int i {}; i < size; ++i) {
        modbusDevice->data(table, address + i, &data);
        sdata += QString::number(data) + ", ";
    }
    qDebug() << "DEBUG: Data writed on start addr: " << address << "; size: " << size << "; data: " + sdata;
}

int ModbusController::connect()
{
    error.internal = Errors::No;
    if (!modbusDevice) {
        error.internal = Errors::MCConnect;
        return error.internal;
    }
    if (modbusDevice && modbusDevice->state() == QModbusDevice::UnconnectedState) {

        modbusDevice->setConnectionParameter(QModbusDevice::SerialPortNameParameter, config.PortName);
        modbusDevice->setConnectionParameter(QModbusDevice::SerialParityParameter, config.Parity);
        modbusDevice->setConnectionParameter(QModbusDevice::SerialBaudRateParameter, config.BaudRate);
        modbusDevice->setConnectionParameter(QModbusDevice::SerialDataBitsParameter, config.DataBits);
        modbusDevice->setConnectionParameter(QModbusDevice::SerialStopBitsParameter, config.StopBits);
        modbusDevice->setServerAddress(config.ServerAddress);

        if (!modbusDevice->connectDevice()) {
            error.qt = modbusDevice->error();
            error.internal = Errors::MCConnect;
        } else {
            controlMsgTimer->start();
        }
    } else {
        error.internal = Errors::MCAlreadyConnected;
    }

    return error.internal;
}

int ModbusController::connect(QString Port, int Parity, int BaudRate, int DataBits, int StopBits, int ServerAddress, int Timeout)
{
    config.PortName = Port;
    config.Parity = Parity;
    config.BaudRate = BaudRate;
    config.DataBits = DataBits;
    config.StopBits = StopBits;
    config.ServerAddress = ServerAddress;
    config.Timeout = Timeout;
    controlMsgTimer->setInterval(Timeout);
    return connect();
}

int ModbusController::disconnect()
{
    error.internal = Errors::No;
    controlMsgTimer->stop();

    if (modbusDevice && modbusDevice->state() == QModbusDevice::ConnectedState) {
        if (!modbusDevice->disconnect()) {
            error.qt = modbusDevice->error();
            error.internal = Errors::MCDisconnect;
        }
    }

    return error.internal;
}

bool ModbusController::isConnected()
{
    return modbusDevice && modbusDevice->state() == QModbusDevice::ConnectedState;
}

int ModbusController::getError()
{
    return error.internal;
}

int ModbusController::writeNewBalance(quint16 value)
{
    error.internal = Errors::No;
    if (modbusDevice && modbusDevice->state() == QModbusDevice::ConnectedState) {
        modbusDevice->setData(QModbusDataUnit::HoldingRegisters, 101, value);
    } else {
        error.internal = Errors::MCConnectionLost;
    }

    return error.internal;
}

int ModbusController::writeButtons(quint16 buttons)
{
    error.internal = Errors::No;
    if (modbusDevice && modbusDevice->state() == QModbusDevice::ConnectedState) {
        modbusDevice->setData(QModbusDataUnit::HoldingRegisters, REG_CMD_FPANEL, buttons);
    } else {
        error.internal = Errors::MCConnectionLost;
    }

    return error.internal;
}

int ModbusController::clearButtonState(int reg, int btn_mask)
{
    error.internal = Errors::No;
    quint16 regdata;

    if (modbusDevice && modbusDevice->state() == QModbusDevice::ConnectedState) {
        modbusDevice->data(QModbusDataUnit::HoldingRegisters, reg, &regdata);
        modbusDevice->setData(QModbusDataUnit::HoldingRegisters, reg, regdata & ~quint16(btn_mask));
    } else {
        error.internal = Errors::MCConnectionLost;
    }

    return error.internal;
}

ModbusController::s_session ModbusController::readInSession()
{
    error.internal = Errors::No;
    s_session session = {};
    quint16 raw_status1 = 0;
    quint16 raw_status2 = 0;
    quint16 time = 0;
    quint16 pause_time = 0;
    quint16 balance = 0;

    if (modbusDevice && modbusDevice->state() == QModbusDevice::ConnectedState) {
        modbusDevice->data(QModbusDataUnit::HoldingRegisters, REG_CMD1_TPANEL, &raw_status1);
        modbusDevice->data(QModbusDataUnit::HoldingRegisters, REG_CMD2_TPANEL, &raw_status2);
        modbusDevice->data(QModbusDataUnit::HoldingRegisters, REG_TIME, &time);
        modbusDevice->data(QModbusDataUnit::HoldingRegisters, REG_BALANCE, &balance);
        modbusDevice->data(QModbusDataUnit::HoldingRegisters, REG_PAUSE_TIME, &pause_time);

        // ChTreid 01.51: биты 14/15 рег.1 — подтверждение запуска программ 7/8.
        // Маска динамическая: её выставляет Engine из настроек кнопок
        // (terminal_settings), чтобы переназначенные биты тоже подтверждались.
        session.buttons = (raw_status1 & m_buttonsMask);
        session.ispause_free = (raw_status2 & 0x4);

        session.balance = balance;
        session.minute = time >> 8;
        session.seconds = time & 0x00FF;

        session.pause_minute = pause_time >> 8;
        session.pause_seconds = pause_time & 0x00FF;
    } else {
        error.internal = Errors::MCConnectionLost;
    }

    return session;
}

void ModbusController::controlMsgTimerSlot()
{
    readControlMsg();
}

// read "Командное слово от ПЛК"(1), "Слово состояния системы от ПЛК"(2)
ModbusController::s_status ModbusController::readStatus()
{
    error.internal = Errors::No;
    quint16 raw_status1 = 0;
    quint16 raw_status2 = 0;
    quint16 balance = 0;
    quint16 time = 0;
    // quint16 pause_time = 0;
    quint16 err = 0;
    quint16 bank_dep = 0;
    s_status status;
    status.raw = 0;
    status.pingerror = error.controlmsg;
    status.bank = false;

    // устройство ещё не создано (работа без ПЛК) — не роняем приложение
    if (!modbusDevice) {
        error.internal = Errors::MCConnectionLost;
        status.pingerror = true;
        return status;
    }

    QModbusDevice::State ms = modbusDevice->state();

    if (ms == QModbusDevice::ConnectedState) {
        if (error.controlmsg) {
            controlMsgTimer->start();
            error.internal = 0;
            status.raw = status.raw | ((error.internal != 0) << 31);
            status.pingerror = (error.internal != 0);
            if (error.internal)
                return status;
        }

        modbusDevice->data(QModbusDataUnit::HoldingRegisters, REG_CMD1_TPANEL, &raw_status1);
        modbusDevice->data(QModbusDataUnit::HoldingRegisters, REG_CMD2_TPANEL, &raw_status2);
        modbusDevice->data(QModbusDataUnit::HoldingRegisters, REG_BALANCE, &balance);
        modbusDevice->data(QModbusDataUnit::HoldingRegisters, REG_TIME, &time);
        modbusDevice->data(QModbusDataUnit::HoldingRegisters, REG_ERROR_CODE, &err);
        modbusDevice->data(QModbusDataUnit::HoldingRegisters, REG_BANK_DEPOSIT, &bank_dep);

        status.session = time != 0;
        status.empty = ((raw_status1 == 0) && (raw_status2 == 0) && (time == 0));
        status.raw = status.raw | (raw_status1 >> 8) | ((raw_status2 & (~(0x2))) << 8);
        status.raw = status.raw | ((time != 0) << 30);
        status.raw = status.raw | ((err != 0) << 29);
        status.raw = status.raw | ((bank_dep != 0) << 28);
        status.bank = bank_dep != 0;

        if (err) {
            error.internal = Errors::MCPLC + err;
        }

        if (!status.empty) {
            if ((raw_status1 & 0x100) || err)
                error.internal = Errors::MCPLC + err;

            // status.session = status.session | ((raw_status1 & 0x600) >> 8);
            status.pause_free = (raw_status2 & 0x4);
        }
    } else {
        error.internal = Errors::MCConnectionLost;
    }

    return status;
}

// ============================================================
// Платёжные счётчики ПЛК (регистры 512..550).
// DWORD занимает два holding-регистра. Порядок слов у ПР200 может быть
// любым (старшее/младшее слово первым), поэтому читаем оба слова и
// выбираем порядок по здравому смыслу:
//   • суммы не больше 100 млн ₽;
//   • «всего» не меньше «за сутки» (счётчики нарастающим итогом).
// Если ни один порядок не проходит — снимок считается невалидным,
// чтобы не отправить в админку мусор.
// ============================================================
static bool readWords(QModbusServer* dev, int addr, quint16* w0, quint16* w1)
{
    return dev->data(QModbusDataUnit::HoldingRegisters, addr, w0)
        && dev->data(QModbusDataUnit::HoldingRegisters, addr + 1, w1);
}

static quint32 combineDword(quint16 w0, quint16 w1, bool highFirst)
{
    return highFirst ? (quint32(w0) << 16 | w1)
                     : (quint32(w1) << 16 | w0);
}

ModbusController::s_payments ModbusController::readPayments()
{
    s_payments p = {};
    p.valid = false;

    if (!modbusDevice || modbusDevice->state() != QModbusDevice::ConnectedState)
        return p;

    quint16 sid0 = 0, sid1 = 0;
    quint16 box0 = 0, box1 = 0;
    quint16 cd0 = 0, cd1 = 0;
    quint16 cld0 = 0, cld1 = 0;
    quint16 ct0 = 0, ct1 = 0;
    quint16 clt0 = 0, clt1 = 0;
    quint16 adv = 0, bal = 0, disc = 0;

    bool ok = true;
    ok = readWords(modbusDevice, REG_PAY_SESSION_ID, &sid0, &sid1) && ok;
    ok = readWords(modbusDevice, REG_PAY_CASHBOX, &box0, &box1) && ok;
    ok = readWords(modbusDevice, REG_PAY_CASH_DAY, &cd0, &cd1) && ok;
    ok = readWords(modbusDevice, REG_PAY_CASHLESS_DAY, &cld0, &cld1) && ok;
    ok = readWords(modbusDevice, REG_PAY_CASH_TOTAL, &ct0, &ct1) && ok;
    ok = readWords(modbusDevice, REG_PAY_CASHLESS_TOTAL, &clt0, &clt1) && ok;
    ok = modbusDevice->data(QModbusDataUnit::HoldingRegisters, REG_PAY_ADVANCE, &adv) && ok;
    ok = modbusDevice->data(QModbusDataUnit::HoldingRegisters, REG_PAY_BALANCE, &bal) && ok;
    ok = modbusDevice->data(QModbusDataUnit::HoldingRegisters, REG_PAY_DISCOUNT, &disc) && ok;

    if (!ok)
        return p;

    // ПЛК ещё не публикует счётчики — все нули, отдавать нечего.
    if (!sid0 && !sid1 && !box0 && !box1 && !cd0 && !cd1
        && !cld0 && !cld1 && !ct0 && !ct1 && !clt0 && !clt1) {
        return p;
    }

    const quint32 kLimit = 100u * 1000u * 1000u; // 100 млн ₽ — выше уже мусор

    // Пробуем low-word-first, затем high-word-first.
    for (int order = 0; order < 2; ++order) {
        const bool highFirst = (order == 1);

        const quint32 cashDay = combineDword(cd0, cd1, highFirst);
        const quint32 cashlessDay = combineDword(cld0, cld1, highFirst);
        const quint32 cashTotal = combineDword(ct0, ct1, highFirst);
        const quint32 cashlessTotal = combineDword(clt0, clt1, highFirst);
        const quint32 cashbox = combineDword(box0, box1, highFirst);

        const bool sane = cashTotal <= kLimit && cashlessTotal <= kLimit
            && cashDay <= kLimit && cashlessDay <= kLimit && cashbox <= kLimit
            && cashTotal >= cashDay && cashlessTotal >= cashlessDay;

        if (!sane)
            continue;

        p.cashDay = cashDay;
        p.cashlessDay = cashlessDay;
        p.cashTotal = cashTotal;
        p.cashlessTotal = cashlessTotal;
        p.cashbox = cashbox;
        p.sessionId = combineDword(sid0, sid1, highFirst);
        p.advance = adv;
        p.sessionBalance = bal;
        p.discount = disc;
        p.valid = true;
        return p;
    }

    return p;
}

int ModbusController::readControlMsg()
{
    error.controlmsg = Errors::No;
    quint16 msg = 0;
    if (modbusDevice && modbusDevice->state() == QModbusDevice::ConnectedState) {
        modbusDevice->data(QModbusDataUnit::HoldingRegisters, REG_PING, &msg);
        if (msg) {
            qDebug() << "readControlMsg: Ok";
            modbusDevice->setData(QModbusDataUnit::HoldingRegisters, REG_PING, 0);
        } else {
            qDebug() << "readControlMsg: MCTimeout";
            error.controlmsg = Errors::MCTimeout;
        }
    } else {
        qDebug() << "readControlMsg: MCConnectionLost";
        error.controlmsg = Errors::MCConnectionLost;
    }
    return error.controlmsg;
}

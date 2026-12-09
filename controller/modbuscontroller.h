#ifndef MODBUSCONTROLLER_H
#define MODBUSCONTROLLER_H

#include <QObject>

#include <QModbusRtuSerialSlave>
#include <QModbusServer>
#include <QSerialPort>
#include <QSerialPortInfo>
#include <QTimer>

#include "errors.h"
#include <QDebug>

#define REG_CMD_FPANEL 0
#define REG_CMD1_TPANEL 1
#define REG_CMD2_TPANEL 2
#define REG_ERROR_CODE 3

#define REG_TIME 5
#define REG_BALANCE 6

#define REG_DISCOUNT_FIX 7
#define REG_DEPOSIT 8
#define REG_DISCOUNT_ACC 9
#define REG_DISCOUNT_DATE 10

#define REG_BANK_DEPOSIT 11

#define REG_SUM_ENCHASH 15
#define REG_PAUSE_TIME 16
#define REG_PING 20

// ============================================================
// Платёжные счётчики ПЛК (документ «Регистры с платежами»).
// Регистры 512+ в карту терминала добавляет ПЛК-мастер; карта
// расширена до 600, иначе записи по этим адресам отбрасывались.
// DWORD = 2 регистра подряд (старшее/младшее слово — см. порядок ниже).
// ============================================================
#define REG_PAY_SESSION_ID  512 // DWORD: ID текущего сеанса
#define REG_PAY_ADVANCE     514 // WORD : аванс текущего сеанса, ₽
#define REG_PAY_BALANCE     515 // WORD : остаток баланса сеанса, ₽
#define REG_PAY_DISCOUNT    516 // WORD : действующая скидка, %
#define REG_PAY_CASHBOX     517 // DWORD: сумма в кассе автомата, ₽
#define REG_PAY_CASH_DAY    519 // DWORD: наличные за сутки, ₽
#define REG_PAY_CASHLESS_DAY 521 // DWORD: безнал за сутки (без депозитных карт), ₽
#define REG_PAY_CASH_TOTAL  523 // DWORD: наличные всего (с обновления проекта ПР200), ₽
#define REG_PAY_CASHLESS_TOTAL 549 // DWORD: безнал всего (с обновления проекта ПР200), ₽

// Верхняя граница карты holding-регистров. Документ использует адреса
// до 550 (DWORD 549 занимает 549 и 550), поэтому 600 с запасом.
#define MODBUS_MAP_SIZE 600

class ModbusController : public QObject {
    Q_OBJECT
public:
    explicit ModbusController(QObject* parent = nullptr);
    ~ModbusController();

    struct s_status {
        bool empty;
        bool pingerror;
        bool pause_free;
        bool bank;
        int session;
        int raw;
    };

    struct s_session {
        unsigned int balance;
        unsigned int minute;
        unsigned int seconds;
        unsigned int buttons;
        unsigned int pause_minute;
        unsigned int pause_seconds;
        bool ispause_free;
    };

    // Снимок платёжных счётчиков ПЛК. valid = false, если ПЛК недоступен
    // или регистры ещё ни разу не были записаны (все нули при пустой кассе).
    struct s_payments {
        bool valid;
        quint32 sessionId;
        quint16 advance;
        quint16 sessionBalance;
        quint16 discount;
        quint32 cashbox;
        quint32 cashDay;
        quint32 cashlessDay;
        quint32 cashTotal;
        quint32 cashlessTotal;
    };

    int create();
    int connect();
    int connect(QString Port, int Parity, int BaudRate, int DataBits, int StopBits, int ServerAddress, int Timeout);
    int disconnect();
    bool isConnected();
    int getError();

    s_session readInSession();
    s_status readStatus();
    int readControlMsg();
    // Платёжные счётчики (наличные/безнал: сутки и всего + касса + сеанс).
    s_payments readPayments();

    int writeButtons(quint16 buttons);
    int clearButtonState(int reg, int btn_mask);

    // Маска подтверждения программ в рег.1. По умолчанию 0xC0FF
    // (биты 0..7 + 14/15 для прошивки 01.51). Это в точности заводская
    // конфигурация босса: 0x00FF | 0x8000 | 0x4000 | 0x40 | 0x20 | 0x10.
    // Если в админке кнопку переназначили на другой бит, маска должна
    // включать и его — иначе ПЛК подтвердит запуск, а терминал его не увидит.
    // Движок пересчитывает её в Engine::applyButtonSettings().
    void setButtonsMask(quint16 mask) { m_buttonsMask = mask ? mask : quint16(0xC0FF); }

    int writeNewBalance(quint16 value);

signals:

private:
    QModbusServer* modbusDevice = nullptr;
    QTimer* controlMsgTimer;

    struct s_error {
        int qt;
        int internal = Errors::No;
        int controlmsg = Errors::No;
    };

    struct s_config {
        QString PortName;
        int BaudRate;
        int DataBits;
        int Parity;
        int StopBits;
        int ServerAddress;
        int Timeout; // seconds
    };

    s_error error;
    s_config config;
    quint16 m_buttonsMask = 0xC0FF;

private slots:
    void controlMsgTimerSlot();
    void DebugDataWriten(QModbusDataUnit::RegisterType table, int address, int size);
};

#endif // MODBUSCONTROLLER_H

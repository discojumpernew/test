import QtQuick 2.15
import QtQuick.Controls 2.5
import QtQuick.Shapes 1.12
//import QtQuick.Dialogs 1.2
import QtQuick.Dialogs
import IPS4MCO 1.0
import "qml/single"

ApplicationWindow {
    id: window
    visible: true
    title: I18n.tr("IPS4MCO")
    flags: Qt.Window | Qt.WindowTitleHint | Qt.CustomizeWindowHint
           | Qt.WindowCloseButtonHint | Qt.WindowStaysOnTopHint | Qt.FramelessWindowHint

    width: Constants.width
    height: Constants.height

    property bool darkTheme: true

    signal qmlSetButtons(int buttons)
    signal qmlClerButtonStateWallet

    property bool isErrorColorCFG: false
    property int currentPage: -1

    FontLoader {
        id: appFont
        source: "qrc:/fonts/TerminatorGenisys.ttf"
        // Шрифт из qrc может иметь имя, отличное от имени файла —
        // берём имя у загруженного FontLoader, а не хардкодим.
        onStatusChanged: {
            if (status === FontLoader.Ready && name && name.length)
                I18n.baseFontFamily = name
        }
    }

    // Любой уход со страницы оплаты мгновенно завершает сессию оплаты:
    // старый WebEngineView/таймеры и запоздавший ответ ЮKassa больше не
    // должны перехватывать следующий платёж.
    function leavePayment() {
        if (currentPage === Constants.sbp)
            p_sbp.cancelPayment()
    }

    Rectangle {
        id: modalOverlay
        anchors.fill: parent
        color: "black"
        opacity: 0.4
        visible: loader.visible
        z: 999

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: {
                /* блокируем клики */
            }
        }
    }

    function changePage(page) {
        Qt.inputMethod.hide()
        leavePayment()
        currentPage = page
        idleTimer.restart()
        var visible_page = [false, false, false, false, false, false, false, false, false, false, false, false, false, false, false]
        visible_page[page] = true

        p_initialization.visible = visible_page[0]
        p_error.visible = visible_page[1]
        p_session.visible = visible_page[2]
        p_login.visible = visible_page[3]
        p_register.visible = visible_page[4]
        p_psection.visible = visible_page[5]
        p_history.visible = visible_page[6]
        p_cash.visible = visible_page[7]
        p_price.visible = visible_page[8]
        p_sbp.visible = visible_page[9]
        p_instruction.visible = visible_page[10]
        p_card.visible = visible_page[11]
        p_idsetup.visible = visible_page[12]
        p_blocked.visible = visible_page[13]
        p_admin.visible = visible_page[14]
    }

    Connections {
        target: backend
        function onShowLoginMessage(isErr, message) {
            p_login.showErrorToast(isErr, message)
        }
        function onMoneyRain(amount) {
            moneyRainOverlay.play()
        }
    }

    // «Денежный дождь»: 3 секунды купюр падают сверху вниз при пополнении ≥1000 ₽.
    // Не перехватывает клики: вместо MouseArea — обычный Item с z поверх экранов.
    Item {
        id: moneyRainOverlay
        anchors.fill: parent
        z: 2000
        visible: false
        clip: true

        function play() {
            visible = true
            hideTimer.restart()
            for (var i = 0; i < notesRepeater.count; ++i) {
                var note = notesRepeater.itemAt(i)
                if (note) {
                    note.resetNote()
                    note.fallAnim.restart()
                    note.spinAnim.restart()
                }
            }
        }

        Timer {
            id: hideTimer
            interval: 3200
            repeat: false
            onTriggered: moneyRainOverlay.visible = false
        }

        Repeater {
            id: notesRepeater
            model: 26

            delegate: Item {
                id: note
                width: 116
                height: 58
                x: (index * 167) % Math.max(1, moneyRainOverlay.width - width)
                y: -100 - (index % 5) * 70
                rotation: (index % 2 === 0 ? -18 : 18)
                opacity: 0.96

                function resetNote() {
                    y = -100 - (index % 5) * 70
                    rotation = (index % 2 === 0 ? -18 : 18)
                    opacity = 0.96
                }

                Rectangle {
                    anchors.fill: parent
                    radius: 8
                    color: "#2f9d63"
                    border.color: "#b9f5cf"
                    border.width: 3

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 6
                        radius: 4
                        color: "transparent"
                        border.color: "#e6fff0"
                        border.width: 2
                    }

                    Text {
                        anchors.centerIn: parent
                        text: "1000 ₽"
                        color: "#f2fff7"
                        font.family: "Segoe UI"
                        font.pointSize: 24
                        font.bold: true
                    }
                }

                NumberAnimation on y {
                    id: fallAnim
                    from: -100 - (index % 5) * 70
                    to: moneyRainOverlay.height + 120
                    duration: 2100 + (index % 6) * 160
                    easing.type: Easing.InQuad
                    running: false
                }

                NumberAnimation on rotation {
                    id: spinAnim
                    from: (index % 2 === 0 ? -18 : 18)
                    to: (index % 2 === 0 ? 140 : -140)
                    duration: 2100 + (index % 6) * 160
                    easing.type: Easing.Linear
                    running: false
                }
            }
        }
    }

    Connections {
        target: backend
        function onShowRegisterMessage(isErr, message) {
            p_register.showErrorToast(isErr, message)
        }
    }

    Connections {
        target: backend
        function onShowSessionMessage(isErr, message) {
            p_session.showErrorToast(isErr, message)
            p_idsetup.showErrorToast(isErr, message)
        }
    }

    Connections {
        target: backend
        function onSetUIConfig(config) {
            window.title = config["Title"]
        }

        function onShowInitialization() {
            changePage(Constants.initialization)
        }

        function onShowPSection() {
            changePage(Constants.psection)
        }

        function onShowPriceList() {
            changePage(Constants.priceList)
        }

        function onShowInstruction() {
            changePage(Constants.instruction)
        }

        function onShowHistory(data) {
            changePage(Constants.history)
            p_history.loadHistoryFromData(data)
        }

        function onShowError() {
            changePage(Constants.error)
        }

        function onShowLogin() {
            p_login.clearFields()
            changePage(Constants.login)
        }

        function onShowCash() {
            changePage(Constants.cash)
        }

        function onShowRegister() {
            p_register.clearFields()
            changePage(Constants.register)
        }

        function onShowWaiting(isWaiting) {
            p_session.isWaiting = isWaiting
            if (isWaiting) {
                p_session.resetButtons()
            }

            // Раньше при входе с нулевым балансом оставался пустой экран:
            // принудительно показываем сессию с заставкой ожидания.
            if ((isWaiting && backend.hasCurrentUser)
                    || (p_initialization.visible && backend.hasIdCode)) {
                changePage(Constants.session)
            }
        }

        function onShowSession() {
            changePage(Constants.session)
        }

        function onShowSbp() {
            p_sbp.cancelPayment()
            p_sbp.resetStackView()
            changePage(Constants.sbp)
        }

        function onShowCard() {
            changePage(Constants.card)
        }

        function onShowIdSetup() {
            changePage(Constants.idsetup)
        }

        function onShowBlockedPage(blocked) {
            if (blocked) {
                changePage(Constants.blocked)
            } else if (p_blocked.visible) {
                changePage(Constants.session)
            }
        }

        function onShowAdmin() {
            p_admin.refreshFromBackend()
            changePage(Constants.admin)
        }
    }

    Connections {
        target: updater
        function onStatusTextChanged() {
            if (updater.statusText !== "") {
                p_session.showErrorToast(false, updater.statusText)
            }
        }
    }

    LoaderDialog {
        id: loader
        darkTheme: window.darkTheme
        onCancelClicked: backend.cancelLoading()
    }

    Connections {
        target: backend
        function onLoadingShown() {
            loader.visible = true
        }

        function onLoadingHidden() {
            loader.visible = false
        }
    }

    Session {
        id: p_session
        anchors.fill: parent
        isWaiting: true
        visible: false
        darkTheme: window.darkTheme
        onThemeToggleRequested: window.darkTheme = !window.darkTheme
    }

    Error {
        id: p_error
        visible: false
        darkTheme: window.darkTheme
    }

    Initialization {
        id: p_initialization
        visible: false
        darkTheme: window.darkTheme
    }

    LoginPage {
        id: p_login
        visible: false
        darkTheme: window.darkTheme
    }

    RegisterPage {
        id: p_register
        visible: false
        darkTheme: window.darkTheme
    }

    PaymentSelection {
        id: p_psection
        visible: false
        darkTheme: window.darkTheme
    }

    HistoryPage {
        id: p_history
        visible: false
        darkTheme: window.darkTheme
    }

    CashPage {
        id: p_cash
        visible: false
        darkTheme: window.darkTheme
    }

    PriceList {
        id: p_price
        visible: false
        darkTheme: window.darkTheme
    }

    SbpPage {
        id: p_sbp
        visible: false
        darkTheme: window.darkTheme
    }

    InstructionPage {
        id: p_instruction
        visible: false
        darkTheme: window.darkTheme
    }

    CardPage {
        id: p_card
        visible: false
        darkTheme: window.darkTheme
    }

    IdSetupPage {
        id: p_idsetup
        visible: false
        darkTheme: window.darkTheme
    }

    BlockedPage {
        id: p_blocked
        visible: false
        darkTheme: window.darkTheme
    }

    AdminPage {
        id: p_admin
        visible: false
        darkTheme: window.darkTheme
    }

    // === Переключатель языка: RU / EN / ZH (RU по умолчанию) ===
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 8
        spacing: 8
        z: 1000

        Repeater {
            model: ["RU", "EN", "ZH"]
            delegate: Rectangle {
                width: 78
                height: 54
                radius: 10
                color: {
                    var code = modelData === "RU" ? "ru" : (modelData === "EN" ? "en" : "zh")
                    return I18n.language === code ? "#00e3f2" : "#202830"
                }
                border.color: "#7bdafa"
                border.width: 2
                Text {
                    anchors.centerIn: parent
                    text: modelData
                    color: I18n.language === (modelData === "RU" ? "ru" : (modelData === "EN" ? "en" : "zh"))
                           ? "#0a0a0a" : "#d3dce2"
                    font.pointSize: 20
                    font.bold: true
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        var code = modelData === "RU" ? "ru" : (modelData === "EN" ? "en" : "zh")
                        if (I18n.language !== code) {
                            I18n.language = code
                            backend.adminSaveSettings({"language": code})
                        }
                        idleTimer.restart()
                    }
                }
            }
        }
    }

    // === Выход из ручной мойки (только пока она активна) ===
    ProgramButton {
        visible: backend.manualWash
        text: I18n.tr("ВЫХОД ИЗ РУЧНОЙ МОЙКИ")
        centerText: true
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: 140
        anchors.rightMargin: 20
        width: 420
        height: 90
        z: 1000
        prog_name.font.pointSize: 26
        onButtonClicked: backend.stopManualWash()
    }

    // === Заставка спящего режима: 3 минуты без навигации ===
    Timer {
        id: idleTimer
        interval: 180000
        repeat: false
        running: true
        onTriggered: idleSplash.visible = true
    }

    Rectangle {
        id: idleSplash
        anchors.fill: parent
        visible: false
        color: "#000000"
        z: 1001

        Image {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -100
            source: "qrc:logoIm"
            width: 460
            height: 230
            fillMode: Image.PreserveAspectFit
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.verticalCenter
            anchors.topMargin: 120
            text: I18n.tr("КОСНИТЕСЬ ЭКРАНА")
            color: "#00e3f2"
            font.family: I18n.fontFamily
            font.pointSize: 40
            font.bold: true
        }

        MouseArea {
            anchors.fill: parent
            onClicked: {
                idleSplash.visible = false
                idleTimer.restart()
            }
        }
    }
}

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
        // Кнопки не должны оставаться поверх нового экрана.
        langExpanded.visible = false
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

        // Если дождь ждёт экран воды — запускаем сразу при переходе в сессию.
        moneyRainOverlay.tryPlay()
    }

    Connections {
        target: backend
        function onShowLoginMessage(isErr, message) {
            p_login.showErrorToast(isErr, message)
        }
        // Дождь запускается ТОЛЬКО после успешного зачисления баланса и
        // только когда на экране уже выбор воды (сессия, не ожидание/оплата).
        // Сигнал движка приходит в момент роста регистра ПЛК — экран в этот
        // миг может ещё быть на оплате, поэтому запоминаем и ждём сессию.
        function onMoneyRain(amount) {
            moneyRainOverlay.pendingAmount = amount
            moneyRainOverlay.tryPlay()
            moneyRainOverlay.waitTimer.restart()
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

        // Ожидаем успешного зачисления + появления экрана воды.
        property int pendingAmount: 0

        function tryPlay() {
            if (pendingAmount <= 0)
                return
            if (window.currentPage === Constants.session && !p_session.isWaiting) {
                pendingAmount = 0
                waitTimer.stop()
                play()
            }
        }

        // Страховка: если экран воды не показался (например, платёж уже в
        // сессии), всё равно проигрываем, чтобы анимация не пропала.
        Timer {
            id: waitTimer
            interval: 4000
            repeat: false
            onTriggered: {
                if (moneyRainOverlay.pendingAmount > 0) {
                    moneyRainOverlay.pendingAmount = 0
                    moneyRainOverlay.play()
                }
            }
        }

        function play() {
            visible = true
            hideTimer.restart()
            for (var i = 0; i < notesRepeater.count; ++i) {
                var note = notesRepeater.itemAt(i)
                if (note) {
                    note.resetNote()
                    note.fallAnim.restart()
                    note.driftAnim.restart()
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
                x: 0
                y: -100
                rotation: 0
                opacity: 0.96

                // Случайные параметры пересчитываются при каждом запуске дождя.
                property real startX: 0
                property real startY: -100
                property real driftX: 0
                property real fallDuration: 2100
                property real startRot: 0
                property real endRot: 0

                function resetNote() {
                    var span = Math.max(1, moneyRainOverlay.width - width)
                    startX = Math.random() * span
                    startY = -80 - Math.random() * 420
                    driftX = (Math.random() - 0.5) * 160
                    startRot = (Math.random() - 0.5) * 60
                    endRot = startRot + (Math.random() - 0.5) * 360
                    fallDuration = 1900 + Math.random() * 1000
                    x = startX
                    y = startY
                    rotation = startRot
                    opacity = 0.96
                }

                Image {
                    anchors.fill: parent
                    source: "qrc:dollar100"
                    fillMode: Image.PreserveAspectFit
                    // Плоская 2D-картинка купюры $100 вместо стилизованного прямоугольника.
                }

                NumberAnimation on y {
                    id: fallAnim
                    from: note.startY
                    to: moneyRainOverlay.height + 120
                    duration: note.fallDuration
                    easing.type: Easing.InQuad
                    running: false
                }

                NumberAnimation on x {
                    id: driftAnim
                    from: note.startX
                    to: note.startX + note.driftX
                    duration: note.fallDuration
                    easing.type: Easing.Linear
                    running: false
                }

                NumberAnimation on rotation {
                    id: spinAnim
                    from: note.startRot
                    to: note.endRot
                    duration: note.fallDuration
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

    // === Переключатель языка: компактная кнопка в левом верхнем углу ===
    // Правило босса: кнопки НИКОГДА не перекрывают текст, интерфейс и логотипы.
    // Поэтому кнопка стоит в свободной левой зоне шапки (шапка x=54..1026,
    // центрированное лого начинается ~x=250), а на админ-панели, где заголовок
    // «АДМИН-ПАНЕЛЬ» прижат влево, переключатель скрывается полностью.
    Item {
        id: langSwitch
        visible: window.currentPage !== Constants.admin
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.leftMargin: 68
        anchors.topMargin: 31
        z: 1000
        width: 260
        height: 44

        property var codes: ["ru", "en", "zh"]
        property var labels: { "ru": "RU", "en": "EN", "zh": "ZH" }

        // Две кнопки НЕтекущего языка — «в зависимости от выбранного языка».
        property var others: codes.filter(function(c) { return c !== I18n.language })

        Rectangle {
            id: langMain
            width: 54
            height: 44
            radius: 10
            color: "#202830"
            border.color: "#7bdafa"
            border.width: 2

            Text {
                anchors.centerIn: parent
                text: langSwitch.labels[I18n.language]
                color: "#00e3f2"
                font.pointSize: 16
                font.bold: true
            }

            MouseArea {
                anchors.fill: parent
                onClicked: {
                    langExpanded.visible = !langExpanded.visible
                    idleTimer.restart()
                }
            }
        }

        Row {
            id: langExpanded
            visible: false
            anchors.left: langMain.right
            anchors.leftMargin: 8
            anchors.verticalCenter: langMain.verticalCenter
            spacing: 8

            Repeater {
                model: langSwitch.others
                delegate: Rectangle {
                    width: 54
                    height: 44
                    radius: 10
                    color: "#202830"
                    border.color: "#7bdafa"
                    border.width: 2

                    Text {
                        anchors.centerIn: parent
                        text: langSwitch.labels[modelData]
                        color: "#d3dce2"
                        font.pointSize: 16
                        font.bold: true
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (I18n.language !== modelData) {
                                I18n.language = modelData
                                backend.adminSaveSettings({"language": modelData})
                            }
                            langExpanded.visible = false
                            idleTimer.restart()
                        }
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

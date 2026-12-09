import QtQuick 2.15
import QtQuick.Controls 2.5
import IPS4MCO 1.0

Item {
    property bool darkTheme: true
    Theme {
        id: themeItem
        dark: darkTheme
    }

    id: root
    width: Constants.width
    height: Constants.height

    FontLoader {
        id: myFont
        source: "qrc:/fonts/TerminatorGenisys.ttf"
    }

    // Вкладки: 0 тарифы, 1 дизайн, 2 программы, 3 платежи.
    // Видимость кнопок (программы/способы оплаты) настраивается здесь же —
    // это те же ключи prog_*/pay_*, которые читает экран мойки.
    property int currentTab: 0
    property string selDesign: "classic"

    // «Какие кнопки показывать на интерфейсе» — локальное состояние панели.
    property bool progTurboV: true
    property bool progVacuumV: true
    property bool progChemistryV: true
    property bool progWaxV: true
    property bool progPinkV: true
    property bool progYellowV: true
    property bool progWhiteV: true
    property bool payCashV: true
    property bool paySbpV: true
    property bool payCardV: true

    property var rates: ({
        "cleaner": 15, "drying": 15, "water": 40, "chemistry": 50,
        "foam": 50, "wax": 50, "pause": 5
    })

    function refreshFromBackend() {
        var r = {}
        r["cleaner"] = parseInt(backend.cleanerRate) || 0
        r["drying"] = parseInt(backend.dryingRate) || 0
        r["water"] = parseInt(backend.waterRate) || 0
        r["chemistry"] = parseInt(backend.chemistryRate) || 0
        r["foam"] = parseInt(backend.foamRate) || 0
        r["wax"] = parseInt(backend.waxRate) || 0
        r["pause"] = parseInt(backend.pauseRate) || 0
        rates = r
        selDesign = backend.designTheme

        progTurboV = backend.progTurbo
        progVacuumV = backend.progVacuum
        progChemistryV = backend.progChemistry
        progWaxV = backend.progWax
        progPinkV = backend.progFoamPink
        progYellowV = backend.progFoamYellow
        progWhiteV = backend.progFoamWhite

        payCashV = backend.payCash
        paySbpV = backend.paySbp
        payCardV = backend.payCard
    }

    function saveAll() {
        var m = {}
        m["rate_cleaner"] = String(rates["cleaner"])
        m["rate_drying"] = String(rates["drying"])
        m["rate_water"] = String(rates["water"])
        m["rate_chemistry"] = String(rates["chemistry"])
        m["rate_foam"] = String(rates["foam"])
        m["rate_wax"] = String(rates["wax"])
        m["rate_pause"] = String(rates["pause"])
        m["design"] = selDesign
        m["prog_turbo"] = progTurboV ? "1" : "0"
        m["prog_vacuum"] = progVacuumV ? "1" : "0"
        m["prog_chemistry"] = progChemistryV ? "1" : "0"
        m["prog_wax"] = progWaxV ? "1" : "0"
        m["prog_pink"] = progPinkV ? "1" : "0"
        m["prog_yellow"] = progYellowV ? "1" : "0"
        m["prog_white"] = progWhiteV ? "1" : "0"
        m["pay_cash"] = payCashV ? "1" : "0"
        m["pay_sbp"] = paySbpV ? "1" : "0"
        m["pay_card"] = payCardV ? "1" : "0"
        backend.adminSaveSettings(m)
    }

    Component.onCompleted: refreshFromBackend()

    Connections {
        target: backend
        function onAdminSettingsSaved(ok) {
            showErrorToast(!ok, ok ? I18n.tr("Настройки сохранены и применены.")
                                   : I18n.tr("Ошибка сохранения. Проверьте сеть."))
        }
        function onShowAdmin() {
            root.refreshFromBackend()
        }
    }

    function showErrorToast(isErr, text) {
        if (hideTimer.running)
            hideTimer.stop()
        toastText.text = text
        errorToast.isErr = isErr
        errorToast.visible = true
        errorToast.opacity = 1
        hideTimer.start()
    }

    Rectangle {
        id: container
        anchors.fill: parent
        color: themeItem.appBackground

        ProgramButton {
            id: admin_back_btn
            text: I18n.tr("ВЫЙТИ")
            centerText: true
            width: 300
            height: 100
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 20
            anchors.rightMargin: 20
            prog_name.font.pointSize: 34
            onButtonClicked: backend.showSession(0)
        }

        Text {
            id: title
            text: I18n.tr("АДМИН-ПАНЕЛЬ")
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.leftMargin: 30
            anchors.topMargin: 40
            color: themeItem.titleColor
            font.pointSize: 42
            font.bold: true
            font.family: I18n.fontFamily
        }

        Row {
            id: tabs
            anchors.top: title.bottom
            anchors.topMargin: 24
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 30
            anchors.rightMargin: 30
            spacing: 14

            Repeater {
                model: ["ТАРИФЫ", "ДИЗАЙН", "ПРОГРАММЫ", "ПЛАТЕЖИ"]

                delegate: Rectangle {
                    width: (parent.width - 3 * 14) / 4
                    height: 90
                    radius: 14
                    color: root.currentTab === index
                           ? (themeItem.dark ? "#f8fafb" : "#ffd66b")
                           : themeItem.buttonTopBackground
                    border.color: root.currentTab === index
                                  ? themeItem.buttonBorderBottomColor
                                  : themeItem.buttonBorderTopColor
                    border.width: 3

                    Text {
                        anchors.centerIn: parent
                        text: I18n.tr(modelData)
                        color: root.currentTab === index
                               ? (themeItem.dark ? "#0a0a0a" : "#3a2c00")
                               : themeItem.buttonTextColor
                        font.pointSize: 20
                        font.bold: true
                        font.family: I18n.fontFamily
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.currentTab = index
                    }
                }
            }
        }

        Item {
            id: content
            anchors.top: tabs.bottom
            anchors.topMargin: 24
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: saveBtn.top
            anchors.bottomMargin: 24
            anchors.leftMargin: 30
            anchors.rightMargin: 30

            Column {
                visible: root.currentTab === 0
                width: parent.width
                spacing: 18

                Text {
                    text: I18n.tr("Тарифы (₽ за минуту или за запуск)")
                    color: themeItem.secondaryTextColor
                    font.pointSize: 24
                    font.family: I18n.fontFamily
                }

                Repeater {
                    model: ListModel {
                        id: ratesModel
                        ListElement { key: "cleaner"; label: "ПЫЛЕСОС" }
                        ListElement { key: "drying"; label: "ТУРБО СУШКА" }
                        ListElement { key: "water"; label: "ВОДА" }
                        ListElement { key: "chemistry"; label: "АКТИВНАЯ ХИМИЯ" }
                        ListElement { key: "foam"; label: "ПЕНА" }
                        ListElement { key: "wax"; label: "ВОСК" }
                        ListElement { key: "pause"; label: "ПАУЗА" }
                    }

                    delegate: Rectangle {
                        width: content.width
                        height: 120
                        radius: 14
                        color: themeItem.buttonTopBackground
                        border.color: themeItem.buttonBorderTopColor
                        border.width: 2

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 28
                            text: I18n.tr(label)
                            color: themeItem.buttonTextColor
                            font.pointSize: 28
                            font.family: I18n.fontFamily
                        }

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right
                            anchors.rightMargin: 24
                            spacing: 16

                            Rectangle {
                                width: 110; height: 90; radius: 12
                                color: themeItem.buttonBottomBackground
                                border.color: themeItem.buttonBorderBottomColor
                                border.width: 2
                                Text {
                                    anchors.centerIn: parent
                                    text: "−"
                                    color: themeItem.buttonTextColor
                                    font.pointSize: 44
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: {
                                        var v = root.rates[key]
                                        if (v > 0) {
                                            var r = Object.assign({}, root.rates)
                                            r[key] = v - 1
                                            root.rates = r
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                width: 190; height: 90; radius: 12
                                color: "transparent"
                                border.color: themeItem.buttonBorderTopColor
                                border.width: 2
                                Text {
                                    anchors.centerIn: parent
                                    text: root.rates[key] + " ₽"
                                    color: themeItem.accentColor
                                    font.pointSize: 34
                                    font.bold: true
                                    font.family: I18n.fontFamily
                                }
                            }

                            Rectangle {
                                width: 110; height: 90; radius: 12
                                color: themeItem.buttonBottomBackground
                                border.color: themeItem.buttonBorderBottomColor
                                border.width: 2
                                Text {
                                    anchors.centerIn: parent
                                    text: "+"
                                    color: themeItem.buttonTextColor
                                    font.pointSize: 44
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: {
                                        var v = root.rates[key]
                                        if (v < 999) {
                                            var r = Object.assign({}, root.rates)
                                            r[key] = v + 1
                                            root.rates = r
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Column {
                visible: root.currentTab === 1
                width: parent.width
                spacing: 24

                Text {
                    text: I18n.tr("Дизайн интерфейса")
                    color: themeItem.secondaryTextColor
                    font.pointSize: 24
                    font.family: I18n.fontFamily
                }

                Row {
                    width: parent.width
                    spacing: 14

                    Repeater {
                        model: [
                            { key: "legacy",  label: "КЛАССИКА 1-Й ВЕРСИИ", bg: "#000000", btn: "#5d7281", ac: "#00e3f2", txt: "#acb6c0" },
                            { key: "classic", label: "КЛАССИЧЕСКИЙ",        bg: "#101820", btn: "#222a30", ac: "#00e3f2", txt: "#d3dce2" },
                            { key: "duck",    label: "С УТКОЙ",             bg: "#eef7ff", btn: "#fffdf5", ac: "#ffb340", txt: "#1d3557" }
                        ]

                        delegate: Rectangle {
                            width: (parent.width - 28) / 3
                            height: 420
                            radius: 20
                            color: modelData.bg
                            border.color: root.selDesign === modelData.key ? modelData.ac : themeItem.buttonBorderTopColor
                            border.width: root.selDesign === modelData.key ? 8 : 3

                            Column {
                                anchors.centerIn: parent
                                spacing: 20
                                width: parent.width - 40

                                Rectangle {
                                    width: Math.min(220, parent.width)
                                    height: 70
                                    radius: 10
                                    color: modelData.btn
                                    border.color: modelData.ac
                                    border.width: 3
                                    Text {
                                        anchors.centerIn: parent
                                        text: I18n.tr("AБВ")
                                        color: modelData.txt
                                        font.pointSize: 24
                                        font.family: I18n.fontFamily
                                    }
                                }

                                Image {
                                    visible: modelData.key === "duck"
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    source: "qrc:duckIcon"
                                    width: 140
                                    height: 140
                                    fillMode: Image.PreserveAspectFit
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: I18n.tr(modelData.label)
                                    color: modelData.txt
                                    font.pointSize: 24
                                    font.bold: true
                                    font.family: I18n.fontFamily
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.WordWrap
                                    width: parent.width
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: root.selDesign === modelData.key ? "✓" : ""
                                    color: modelData.ac
                                    font.pointSize: 30
                                    font.bold: true
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                // Применяем сразу и сохраняем в БД, не дожидаясь
                                // кнопки СОХРАНИТЬ: иначе выбор дизайна выглядел
                                // как «не меняется» (перезапись при след. опросе).
                                onClicked: {
                                    root.selDesign = modelData.key
                                    backend.adminSaveSettings({ "design": modelData.key })
                                }
                            }
                        }
                    }
                }
            }

            // ---------- ПРОГРАММЫ: какие кнопки видны на экране мойки ----------
            Column {
                visible: root.currentTab === 2
                width: parent.width
                spacing: 18

                Text {
                    text: I18n.tr("Какие программы показывать на экране мойки")
                    color: themeItem.secondaryTextColor
                    font.pointSize: 24
                    font.family: I18n.fontFamily
                }

                Repeater {
                    model: ListModel {
                        id: progModel
                        ListElement { key: "turbo";     label: "ТУРБО СУШКА" }
                        ListElement { key: "vacuum";    label: "ПЫЛЕСОС" }
                        ListElement { key: "chemistry"; label: "АКТИВНАЯ ХИМИЯ" }
                        ListElement { key: "wax";       label: "ВОСК" }
                        ListElement { key: "pink";      label: "ПЕНА РОЗОВАЯ" }
                        ListElement { key: "yellow";    label: "ПЕНА ЖЕЛТАЯ" }
                        ListElement { key: "white";     label: "ПЕНА БЕЛАЯ" }
                    }

                    delegate: Rectangle {
                        width: content.width
                        height: 120
                        radius: 14
                        color: themeItem.buttonTopBackground
                        border.color: themeItem.buttonBorderTopColor
                        border.width: 2

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 28
                            text: I18n.tr(label)
                            color: themeItem.buttonTextColor
                            font.pointSize: 28
                            font.family: I18n.fontFamily
                        }

                        Rectangle {
                            id: progSwitch
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right
                            anchors.rightMargin: 28
                            width: 150
                            height: 80
                            radius: 40
                            color: progSwitch.isOn ? "#3fce6a" : themeItem.buttonBottomBackground
                            border.color: themeItem.buttonBorderTopColor
                            border.width: 2

                            property bool isOn: {
                                if (key === "turbo") return root.progTurboV
                                if (key === "vacuum") return root.progVacuumV
                                if (key === "chemistry") return root.progChemistryV
                                if (key === "wax") return root.progWaxV
                                if (key === "pink") return root.progPinkV
                                if (key === "yellow") return root.progYellowV
                                return root.progWhiteV
                            }

                            Rectangle {
                                width: 64
                                height: 64
                                radius: 32
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: progSwitch.isOn ? parent.right : parent.left
                                anchors.leftMargin: progSwitch.isOn ? -72 : 8
                                color: "#ffffff"
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    var nv = !progSwitch.isOn
                                    if (key === "turbo") root.progTurboV = nv
                                    else if (key === "vacuum") root.progVacuumV = nv
                                    else if (key === "chemistry") root.progChemistryV = nv
                                    else if (key === "wax") root.progWaxV = nv
                                    else if (key === "pink") root.progPinkV = nv
                                    else if (key === "yellow") root.progYellowV = nv
                                    else root.progWhiteV = nv
                                }
                            }
                        }
                    }
                }
            }

            // ---------- ПЛАТЕЖИ: какие способы оплаты доступны ----------
            Column {
                visible: root.currentTab === 3
                width: parent.width
                spacing: 18

                Text {
                    text: I18n.tr("Способы оплаты для клиентов")
                    color: themeItem.secondaryTextColor
                    font.pointSize: 24
                    font.family: I18n.fontFamily
                }

                Repeater {
                    model: ListModel {
                        id: payModel
                        ListElement { key: "cash"; label: "НАЛИЧНЫЕ" }
                        ListElement { key: "sbp";  label: "СБП (QR-КОД)" }
                        ListElement { key: "card"; label: "БАНКОВСКАЯ КАРТА" }
                    }

                    delegate: Rectangle {
                        width: content.width
                        height: 130
                        radius: 14
                        color: themeItem.buttonTopBackground
                        border.color: themeItem.buttonBorderTopColor
                        border.width: 2

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 28
                            text: I18n.tr(label)
                            color: themeItem.buttonTextColor
                            font.pointSize: 28
                            font.family: I18n.fontFamily
                        }

                        Rectangle {
                            id: paySwitch
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right
                            anchors.rightMargin: 28
                            width: 150
                            height: 80
                            radius: 40
                            color: paySwitch.isOn ? "#3fce6a" : themeItem.buttonBottomBackground
                            border.color: themeItem.buttonBorderTopColor
                            border.width: 2

                            property bool isOn: {
                                if (key === "cash") return root.payCashV
                                if (key === "sbp") return root.paySbpV
                                return root.payCardV
                            }

                            Rectangle {
                                width: 64
                                height: 64
                                radius: 32
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: paySwitch.isOn ? parent.right : parent.left
                                anchors.leftMargin: paySwitch.isOn ? -72 : 8
                                color: "#ffffff"
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    var nv = !paySwitch.isOn
                                    if (key === "cash") root.payCashV = nv
                                    else if (key === "sbp") root.paySbpV = nv
                                    else root.payCardV = nv
                                }
                            }
                        }
                    }
                }
            }
        }

        ProgramButton {
            id: manual_btn
            text: I18n.tr("РУЧНАЯ МОЙКА")
            centerText: true
            anchors.bottom: saveBtn.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 30
            anchors.rightMargin: 30
            anchors.bottomMargin: 14
            height: 90
            prog_name.font.pointSize: 32
            onButtonClicked: backend.startManualWash()
        }

        ProgramButton {
            id: saveBtn
            text: I18n.tr("СОХРАНИТЬ")
            centerText: true
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 30
            anchors.rightMargin: 30
            anchors.bottomMargin: 30
            height: 130
            prog_name.font.pointSize: 42
            onButtonClicked: root.saveAll()
        }
    }

    Item {
        id: errorContainer
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: 160
        height: 80
        z: 999

        Rectangle {
            id: errorToast
            width: parent.width - (parent.width / 15) * 2
            anchors.horizontalCenter: parent.horizontalCenter
            height: parent.height
            color: isErr ? Qt.rgba(1, 0, 0, 0.5) : Qt.rgba(0, 1, 0, 0.5)
            radius: 10
            opacity: 0
            visible: false
            property bool isErr: true

            Text {
                id: toastText
                anchors.centerIn: parent
                color: "white"
                font.pixelSize: 30
                font.bold: true
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                font.family: I18n.fontFamily
            }

            Behavior on opacity {
                NumberAnimation { duration: 300 }
            }

            Timer {
                id: hideTimer
                interval: 3000
                running: false
                repeat: false
                onTriggered: {
                    errorToast.opacity = 0
                    hideTimer.running = false
                    errorToast.visible = false
                }
            }
        }
    }
}

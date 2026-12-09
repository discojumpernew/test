import QtQuick 2.15
import IPS4MCO 1.0

Rectangle {
    id: container
    property bool darkTheme: true
    signal themeToggleRequested

    Theme {
        id: themeItem
        dark: darkTheme
    }

    width: Constants.width
    height: Constants.height
    color: themeItem.appBackground

    property alias balance: balance
    property alias btn10: btn10
    property alias btn9: btn9
    property alias btn8: btn8
    property alias btn7: btn7
    property alias btn6: btn6
    property alias btn5: btn5
    property alias btn4: btn4
    property alias btn3: btn3
    property alias btn2: btn2
    property alias btn1: btn1
    property alias pause_btn: pause_btn
    property alias login_btn: login_btn
    property alias price_btn: price_btn
    property alias hideTimer: hideTimer
    property alias errorToast: errorToast
    property alias errorText: errorText
    property alias histroy_btn: histroy_btn
    property alias instruction_btn: instruction_btn
    property alias gates_btn: gates_btn
    property bool isWaiting: false

    // Заставка показывается не мгновенно, а после устойчивого ожидания.
    // Причина: во время мойки ПЛК на мгновение сбрасывает бит сессии
    // (подтверждение программы, пауза, переключение) — терминал успевал
    // мигнуть заставкой поверх рабочего экрана. Теперь заставка
    // включается только если ожидание длится дольше splashDelay.
    property bool splashArmed: false
    readonly property int splashDelay: 3000

    onIsWaitingChanged: {
        if (isWaiting) {
            splashArmed = false
            splashArmedTimer.restart()
        } else {
            splashArmedTimer.stop()
            splashArmed = false
        }
    }

    Component.onCompleted: {
        // При старте isWaiting задаётся инициализатором (main.qml), поэтому
        // onIsWaitingChanged не срабатывает — взводим таймер заставки вручную,
        // иначе на холодном старте заставка не появится до первой смены фаз.
        if (isWaiting)
            splashArmedTimer.restart()
    }

    Timer {
        id: splashArmedTimer
        interval: container.splashDelay
        repeat: false
        onTriggered: container.splashArmed = true
    }

    // Админ-настройки: какие программы показывать. Скрытые кнопки убираются,
    // оставшиеся растягиваются на весь ряд.
    readonly property int foamBtnCount: (backend.progFoamPink ? 1 : 0)
                                        + (backend.progFoamYellow ? 1 : 0)
                                        + (backend.progFoamWhite ? 1 : 0)
    readonly property int chemBtnCount: (backend.progChemistry ? 1 : 0)
                                        + (backend.progWax ? 1 : 0)
                                        + (backend.progTurbo ? 1 : 0)
                                        + (backend.progVacuum ? 1 : 0)
    function rowWidth(count, parentWidth) {
        return count > 0 ? (parentWidth - 20 * (count - 1)) / count : 0
    }

    FontLoader {
        id: myFont
        source: "qrc:/fonts/TerminatorGenisys.ttf"
    }

    Item {
        id: errorContainer
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: 50
        height: 80
        z: 999

        Rectangle {
            id: errorToast
            width: parent.width - (parent.width / 15) * 2
            anchors.horizontalCenter: parent.horizontalCenter
            height: parent.height

            color: isErr ? Qt.rgba(1, 0, 0, 0.8) : Qt.rgba(0, 1, 0, 0.8)
            radius: 10
            opacity: 0
            visible: false
            property bool isErr: true

            Text {
                id: errorText
                anchors.centerIn: parent
                color: "white"
                font.pixelSize: 30
                font.bold: true
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }

            Timer {
                id: hideTimer
                interval: 3000
                running: false
                repeat: false
            }
        }
    }

    Rectangle {
        id: header
        width: parent.width / 10 * 9
        height: parent.height / 18
        color: darkTheme ? "#111518" : "#1c2226"
        radius: 24
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top

        Row {
            height: parent.height
            anchors.verticalCenter: parent.verticalCenter
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 24

            // Утка — видна только в дизайне "с уткой"
            Image {
                id: duckLogo
                visible: themeItem.isDuck
                source: "qrc:duckIcon"
                height: parent.height - 16
                width: height
                anchors.verticalCenter: parent.verticalCenter
                fillMode: Image.PreserveAspectFit
            }

            Text {
                id: logo
                height: parent.height
                anchors.verticalCenter: parent.verticalCenter
                verticalAlignment: Text.AlignVCenter
                text: I18n.tr("voda")
                color: "#ffffff"
                font.pixelSize: 56
                font.bold: true
                font.letterSpacing: 2
                font.family: I18n.fontFamily
                font.styleName: "Bold Italic"
            }

            Rectangle {
                id: sep
                height: parent.height - 30
                width: 4
                anchors.verticalCenter: parent.verticalCenter
                radius: 2
                color: "#ffffff"
                opacity: 0.7
            }

            Text {
                id: title
                height: parent.height
                anchors.verticalCenter: parent.verticalCenter
                verticalAlignment: Text.AlignVCenter
                font.pointSize: themeItem.fontSize
                minimumPointSize: themeItem.fontSizeSmall
                fontSizeMode: Text.Fit
                wrapMode: Text.WordWrap
                font.family: themeItem.fontFamily
                font.weight: themeItem.fontWeight
                color: "#ffffff"
                text: I18n.tr("Self Service")
            }
        }
    }

    ProgramButton {
        id: theme_toggle_btn
        darkTheme: container.darkTheme
        width: 80
        height: 80
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: 10
        anchors.rightMargin: 10
        text: container.darkTheme ? "☀" : "🌙"
        prog_name.font.pointSize: 48
        enabled: true

        onButtonClicked: {
            container.themeToggleRequested()
        }
    }

    ProgramButton {
        id: balance
        darkTheme: container.darkTheme
        property alias textBalance: text_balance.text

        width: parent.width / 10 * 9
        height: parent.height / 7
        anchors.top: header.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        textBalance: (isWaiting ? "Нажмите сюда,\nчтобы пополнить" : (backend.balance + "₽"))
        text: ""
        enabled: true

        Image {
            id: balance_icon
            source: "qrc:balanceIcon"
            width: parent.height * 0.95
            height: parent.height * 0.95
            fillMode: Image.PreserveAspectFit
            anchors.left: parent.left
            anchors.leftMargin: 0
            anchors.verticalCenter: parent.verticalCenter
            z: 10
        }

        Text {
            id: label_balance
            text: I18n.tr("БАЛАНС")
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 15
            height: parent.height * 0.25
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
            color: themeItem.secondaryTextColor
            font.bold: true
            font.pixelSize: themeItem.fontSizeLarge
            font.family: I18n.fontFamily
        }

        Text {
            id: text_balance
            text: "0"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: label_balance.bottom
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 15
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
            color: themeItem.accentColor
            font.pixelSize: Constants.res1920_1080 ? (isWaiting ? 40 : 180) : (isWaiting ? 36 : 140)
            font.bold: true
        }
    }

    ProgramButton {
        id: histroy_btn
        darkTheme: container.darkTheme
        width: parent.width / 6 * 0.65
        height: width
        anchors.top: header.bottom
        anchors.left: balance.right
        anchors.leftMargin: 10
        text: ""
        visible: backend.hasCurrentUser

        Column {
            anchors.centerIn: parent
            spacing: 5
            width: parent.width - 5
            height: parent.height - 5

            Image {
                source: "qrc:historyIn"
                width: parent.width
                height: parent.height
                fillMode: Image.PreserveAspectFit
            }
        }
    }

    Item {
        id: time_div
        width: parent.width / 10 * 9
        height: parent.height / 9
        anchors.top: balance.bottom
        anchors.topMargin: Constants.res1920_1080 ? 30 : 20
        anchors.horizontalCenter: parent.horizontalCenter

        property alias textBalance: text_balance.text
        property alias textTime: text_time.text
        property alias text_balance: text_balance
        property alias text_time: text_time

        Rectangle {
            id: time_border
            anchors.fill: parent
            radius: 30

            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: themeItem.buttonBorderTopColor
                }
                GradientStop {
                    position: 1.0
                    color: themeItem.buttonBorderBottomColor
                }
            }
        }

        Rectangle {
            id: time_bg
            anchors.fill: parent
            anchors.margins: 4
            radius: 26

            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: themeItem.buttonTopColor
                }
                GradientStop {
                    position: 1.0
                    color: themeItem.buttonBottomColor
                }
            }
        }

        Item {
            id: timer
            anchors.fill: parent

            Text {
                id: label_time
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: parent.height / 20
                height: parent.height * 0.15
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignHCenter
                color: themeItem.secondaryTextColor
                font.pixelSize: 50
                text: I18n.tr("ВРЕМЯ")
                font.family: I18n.fontFamily
            }

            Text {
                id: text_time
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: label_time.bottom
                anchors.bottom: parent.bottom
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignHCenter
                color: themeItem.accentColor
                font.pixelSize: Constants.res1920_1080 ? 100 : 70
                font.bold: true
                text: backend.time
            }
        }
    }

    Rectangle {
        id: header2
        width: time_div.width - 40
        height: parent.height / 25
        color: "transparent"
        visible: false // полоска «ЧИСТАЯ ВОДА» убрана по просьбе — место занимает невидимо, вёрстка не едет
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: time_div.bottom

        Row {
            id: headerRow
            anchors.fill: parent
            spacing: 15

            Rectangle {
                width: (headerRow.width - headerText.width - headerRow.spacing * 2) / 2
                height: 3
                radius: height / 2
                anchors.verticalCenter: parent.verticalCenter
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop {
                        position: 0.0
                        color: "transparent"
                    }
                    GradientStop {
                        position: 0.15
                        color: themeItem.lineColor
                    }
                    GradientStop {
                        position: 0.85
                        color: themeItem.lineColor
                    }
                    GradientStop {
                        position: 1.0
                        color: "transparent"
                    }
                }
            }

            Text {
                id: headerText
                text: I18n.tr("ЧИСТАЯ ВОДА")
                color: themeItem.textColor
                font.pointSize: themeItem.fontSizeSmall
                minimumPointSize: themeItem.fontSizeSmall
                fontSizeMode: Text.Fit
                font.family: I18n.fontFamily
                anchors.verticalCenter: parent.verticalCenter
            }

            Rectangle {
                width: (headerRow.width - headerText.width - headerRow.spacing * 2) / 2
                height: 3
                radius: height / 2
                anchors.verticalCenter: parent.verticalCenter
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop {
                        position: 0.0
                        color: "transparent"
                    }
                    GradientStop {
                        position: 0.15
                        color: themeItem.lineColor
                    }
                    GradientStop {
                        position: 0.85
                        color: themeItem.lineColor
                    }
                    GradientStop {
                        position: 1.0
                        color: "transparent"
                    }
                }
            }
        }
    }

    Rectangle {
        id: waterRect
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: header2.bottom
        width: parent.width / 10 * 9
        height: parent.height / 6
        radius: 30
        border.color: themeItem.appBackground
        border.width: 0

        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: themeItem.appBackground
            }
            GradientStop {
                position: 1.0
                color: themeItem.appBackground
            }
        }

        Row {
            id: waterRow
            anchors.fill: parent
            spacing: 20

            ProgramButton {
                id: btn5
                darkTheme: container.darkTheme
                width: (parent.width - 40) / 3
                height: parent.height
                enableBorder: true
                enabled: !container.isWaiting
                text: ""
                iconSource: "qrc:weakPressureIcon"
                iconSize: 0.7
                iconOffsetY: -30

                Text {
                    horizontalAlignment: Text.AlignHCenter
                    text: I18n.tr("ВОДА\nСЛАБОЕ\nДАВЛЕНИЕ")
                    color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                    font.family: I18n.fontFamily
                    font.pointSize: themeItem.fontSize - 6
                    minimumPointSize: 14
                    fontSizeMode: Text.Fit
                    font.weight: themeItem.fontWeight
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    anchors.bottomMargin: 32
                    verticalAlignment: Text.AlignBottom
                }
            }

            ProgramButton {
                id: btn4
                darkTheme: container.darkTheme
                width: (parent.width - 40) / 3
                height: parent.height
                enableBorder: true
                enabled: !container.isWaiting
                text: ""
                iconSource: "qrc:averagePressureIcon"
                iconSize: 0.65
                iconOffsetY: -20

                Text {
                    horizontalAlignment: Text.AlignHCenter
                    text: I18n.tr("ВОДА\nСРЕДНЕЕ\nДАВЛЕНИЕ")
                    color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                    font.family: I18n.fontFamily
                    font.pointSize: themeItem.fontSize - 6
                    minimumPointSize: 14
                    fontSizeMode: Text.Fit
                    font.weight: themeItem.fontWeight
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    anchors.bottomMargin: 32
                    verticalAlignment: Text.AlignBottom
                }
            }

            ProgramButton {
                id: btn3
                darkTheme: container.darkTheme
                width: (parent.width - 40) / 3
                height: parent.height
                enableBorder: true
                enabled: !container.isWaiting
                text: ""
                iconSource: "qrc:strongPressureIcon"
                iconSize: 0.65
                iconOffsetY: -20

                Text {
                    horizontalAlignment: Text.AlignHCenter
                    text: I18n.tr("ВОДА\nВЫСОКОЕ\nДАВЛЕНИЕ")
                    color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                    font.family: I18n.fontFamily
                    font.pointSize: themeItem.fontSize - 6
                    minimumPointSize: 14
                    fontSizeMode: Text.Fit
                    font.weight: themeItem.fontWeight
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    anchors.bottomMargin: 32
                    verticalAlignment: Text.AlignBottom
                }
            }
        }
    }

    Rectangle {
        id: header3
        width: time_div.width - 40
        height: parent.height / 25
        color: "transparent"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: waterRect.bottom

        Row {
            id: headerRowM
            anchors.fill: parent
            spacing: 15

            Rectangle {
                width: Math.max(
                           0,
                           (headerRowM.width - headerTextM.width - headerRowM.spacing * 2) / 2)
                height: 3
                radius: height / 2
                anchors.verticalCenter: parent.verticalCenter
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop {
                        position: 0.0
                        color: "transparent"
                    }
                    GradientStop {
                        position: 0.15
                        color: themeItem.lineColor
                    }
                    GradientStop {
                        position: 0.85
                        color: themeItem.lineColor
                    }
                    GradientStop {
                        position: 1.0
                        color: "transparent"
                    }
                }
            }

            Text {
                id: headerTextM
                anchors.verticalCenter: parent.verticalCenter
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignHCenter
                font.pointSize: themeItem.fontSizeSmall
                minimumPointSize: themeItem.fontSizeSmall
                fontSizeMode: Text.Fit
                wrapMode: Text.WordWrap
                font.family: I18n.fontFamily
                color: themeItem.textColor
                text: I18n.tr("ОСНОВНАЯ МОЙКА")
            }

            Rectangle {
                width: Math.max(
                           0,
                           (headerRowM.width - headerTextM.width - headerRowM.spacing * 2) / 2)
                height: 3
                radius: height / 2
                anchors.verticalCenter: parent.verticalCenter
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop {
                        position: 0.0
                        color: "transparent"
                    }
                    GradientStop {
                        position: 0.15
                        color: themeItem.lineColor
                    }
                    GradientStop {
                        position: 0.85
                        color: themeItem.lineColor
                    }
                    GradientStop {
                        position: 1.0
                        color: "transparent"
                    }
                }
            }
        }
    }

    Row {
        id: mainCleaning1
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: header3.bottom
        width: parent.width / 10 * 9
        height: parent.height / 7
        spacing: 20

        ProgramButton {
            id: btn6
            darkTheme: container.darkTheme
            visible: backend.progFoamPink
            width: container.rowWidth(container.foamBtnCount, parent.width)
            height: parent.height
            iconSource: "qrc:foamPinkIcon"
            iconSize: 0.65
            text: ""
            iconOffsetY: -20
            enabled: !container.isWaiting

            Text {
                horizontalAlignment: Text.AlignHCenter
                text: I18n.tr("ПЕНА\nРОЗОВАЯ")
                color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                font.family: I18n.fontFamily
                font.pointSize: themeItem.fontSize - 4
                font.weight: themeItem.fontWeight
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: 24
                verticalAlignment: Text.AlignBottom
            }
        }

        ProgramButton {
            id: btn7
            darkTheme: container.darkTheme
            visible: backend.progFoamYellow
            width: container.rowWidth(container.foamBtnCount, parent.width)
            height: parent.height
            text: ""
            iconSource: "qrc:foamYellowIcon"
            iconSize: 0.65
            iconOffsetY: -20
            enabled: !container.isWaiting

            Text {
                horizontalAlignment: Text.AlignHCenter
                text: I18n.tr("ПЕНА\nЖЕЛТАЯ")
                color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                font.family: I18n.fontFamily
                font.pointSize: themeItem.fontSize - 4
                font.weight: themeItem.fontWeight
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: 24
                verticalAlignment: Text.AlignBottom
            }
        }

        ProgramButton {
            id: btn8
            darkTheme: container.darkTheme
            visible: backend.progFoamWhite
            width: container.rowWidth(container.foamBtnCount, parent.width)
            height: parent.height
            iconSource: "qrc:foamWhiteIcon"
            text: ""
            iconSize: 0.65
            iconOffsetY: -20
            enabled: !container.isWaiting

            Text {
                horizontalAlignment: Text.AlignHCenter
                text: I18n.tr("ПЕНА\nБЕЛАЯ")
                color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                font.family: I18n.fontFamily
                font.pointSize: themeItem.fontSize - 4
                font.weight: themeItem.fontWeight
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: 24
                verticalAlignment: Text.AlignBottom
            }
        }
    }

    Row {
        id: mainCleaning2
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: mainCleaning1.bottom
        anchors.topMargin: 20
        width: parent.width / 10 * 9
        height: parent.height / 8
        spacing: 20

        ProgramButton {
            id: btn9
            darkTheme: container.darkTheme
            visible: backend.progChemistry
            width: container.rowWidth(container.chemBtnCount, parent.width)
            height: parent.height
            iconSource: "qrc:chemistryIcon"
            iconSize: 0.6
            iconOffsetY: -10
            text: ""
            enabled: !container.isWaiting

            Text {
                horizontalAlignment: Text.AlignHCenter
                text: I18n.tr("АКТИВНАЯ\nХИМИЯ")
                color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                font.family: I18n.fontFamily
                font.pointSize: themeItem.fontSize - 8
                font.weight: themeItem.fontWeight
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: 24
                verticalAlignment: Text.AlignBottom
            }
        }

        ProgramButton {
            id: btn10
            darkTheme: container.darkTheme
            visible: backend.progWax
            width: container.rowWidth(container.chemBtnCount, parent.width)
            height: parent.height
            iconSource: "qrc:waxIcon"
            iconSize: 0.6
            iconOffsetY: -10
            text: ""
            enabled: !container.isWaiting

            Text {
                horizontalAlignment: Text.AlignHCenter
                text: I18n.tr("ВОСК")
                color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                font.family: I18n.fontFamily
                font.pointSize: themeItem.fontSize - 4
                font.weight: themeItem.fontWeight
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: 32
                verticalAlignment: Text.AlignBottom
            }
        }

        ProgramButton {
            id: btn1
            darkTheme: container.darkTheme
            visible: backend.progTurbo
            width: container.rowWidth(container.chemBtnCount, parent.width)
            height: parent.height
            iconSource: "qrc:turboIcon"
            iconSize: 0.6
            iconOffsetY: -10
            text: ""
            enabled: !container.isWaiting

            Text {
                horizontalAlignment: Text.AlignHCenter
                text: I18n.tr("ТУРБО\nСУШКА")
                color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                font.family: I18n.fontFamily
                font.pointSize: themeItem.fontSize - 8
                font.weight: themeItem.fontWeight
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: 24
                verticalAlignment: Text.AlignBottom
            }
        }

        ProgramButton {
            id: btn2
            darkTheme: container.darkTheme
            visible: backend.progVacuum
            width: container.rowWidth(container.chemBtnCount, parent.width)
            height: parent.height
            iconSource: "qrc:vacuumIcon"
            iconSize: 0.6
            iconOffsetY: -10
            text: ""
            enabled: !container.isWaiting

            Text {
                horizontalAlignment: Text.AlignHCenter
                text: I18n.tr("ПЫЛЕСОС")
                color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                font.family: I18n.fontFamily
                font.pointSize: themeItem.fontSize - 4
                font.weight: themeItem.fontWeight
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: 32
                verticalAlignment: Text.AlignBottom
            }
        }
    }

    Row {
        id: mainCleaning3
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: mainCleaning2.bottom
        anchors.topMargin: 20
        width: parent.width / 10 * 9
        height: parent.height / 8
        spacing: 20

        ProgramButton {
            id: gates_btn
            darkTheme: container.darkTheme
            width: (parent.width - 80) / 5
            height: parent.height
            text: ""
            iconSource: "qrc:gateIcon"
            iconSize: 0.46
            iconOffsetY: 36
            enabled: !container.isWaiting

            Text {
                horizontalAlignment: Text.AlignHCenter
                text: I18n.tr("ВОРОТА")
                color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                font.family: I18n.fontFamily
                font.pointSize: themeItem.fontSize + 2
                minimumPointSize: 14
                fontSizeMode: Text.Fit
                font.weight: themeItem.fontWeight
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: 34
                verticalAlignment: Text.AlignBottom
            }
        }

        ProgramButton {
            id: pause_btn
            darkTheme: container.darkTheme
            width: (parent.width - 80) / 5
            height: parent.height
            text: ""
            iconSource: "qrc:pauseIcon"
            iconSize: 0.4
            iconOffsetY: 36
            enabled: !container.isWaiting

            Text {
                horizontalAlignment: Text.AlignHCenter
                text: I18n.tr("ПАУЗА")
                color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                font.family: I18n.fontFamily
                font.pointSize: themeItem.fontSize + 2
                minimumPointSize: 14
                fontSizeMode: Text.Fit
                font.weight: themeItem.fontWeight
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: 34
                verticalAlignment: Text.AlignBottom
            }
        }

        ProgramButton {
            id: login_btn
            darkTheme: container.darkTheme
            width: (parent.width - 80) / 5
            height: parent.height
            text: ""
            iconSource: "qrc:loginIcon"
            iconSize: 0.46
            iconOffsetY: 20
            enabled: true

            Text {
                horizontalAlignment: Text.AlignHCenter
                text: backend.hasCurrentUser ? "ВЫХОД ИЗ\nАККАУНТА" : "ВХОД В\nЛИЧНЫЙ\nКАБИНЕТ"
                color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                font.family: I18n.fontFamily
                font.pointSize: themeItem.fontSize - 12
                minimumPointSize: 11
                fontSizeMode: Text.Fit
                font.weight: themeItem.fontWeight
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: 14
                verticalAlignment: Text.AlignBottom
            }
        }

        ProgramButton {
            id: price_btn
            darkTheme: container.darkTheme
            width: (parent.width - 80) / 5
            height: parent.height
            text: ""
            iconSource: "qrc:priceIcon"
            iconSize: 0.46
            iconOffsetY: 36
            enabled: true

            Text {
                horizontalAlignment: Text.AlignHCenter
                text: I18n.tr("ПРАЙС")
                color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                font.family: I18n.fontFamily
                font.pointSize: themeItem.fontSize + 2
                minimumPointSize: 14
                fontSizeMode: Text.Fit
                font.weight: themeItem.fontWeight
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: 34
                verticalAlignment: Text.AlignBottom
            }
        }

        ProgramButton {
            id: instruction_btn
            darkTheme: container.darkTheme
            width: (parent.width - 80) / 5
            height: parent.height
            text: ""
            iconSource: "qrc:instructionIcon"
            iconSize: 0.46
            iconOffsetY: 36
            enabled: true

            Text {
                horizontalAlignment: Text.AlignHCenter
                text: I18n.tr("ИНСТРУКЦИЯ")
                color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                font.family: I18n.fontFamily
                font.pointSize: themeItem.fontSize - 12
                minimumPointSize: 11
                fontSizeMode: Text.Fit
                font.weight: themeItem.fontWeight
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: 34
                verticalAlignment: Text.AlignBottom
            }
        }
    }

    // ===== Заставка ожидания: 4 жирные кнопки (видна, пока нет сессии) =====
    Rectangle {
        id: waitingSplash
        visible: container.isWaiting && container.splashArmed
        color: "transparent"
        z: 500
        anchors.left: parent.left
        anchors.right: parent.right
        // Закрываем ВСЮ область под шапкой: баланс и время в режиме
        // ожидания не показываются, остаются только 4 большие кнопки.
        anchors.top: header.bottom
        anchors.bottom: parent.bottom

        // Заставка — обычная картинка. Видео и QtMultimedia полностью убраны:
        // плагин QtMultimedia на терминале падал и приложение молча не
        // открывалось. Статичный Image не зависит ни от каких плагинов.
        Rectangle {
            anchors.fill: parent
            color: themeItem.appBackground
        }
        Image {
            anchors.fill: parent
            source: "qrc:splash"
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            // Исходник отдаётся в 2160x3840 (2x от экрана): при выводе на
            // 1080x1920 Qt уменьшает его, а mipmap убирает «лестницу» на
            // буквах. Без этого картинка выглядела пиксельной.
            mipmap: true
            smooth: true
            z: 0
        }

        // Не даём кликам «проваливаться» на спрятанные кнопки баланса/времени.
        // Без z: кнопки-будущие сиблинги (Column ниже) рисуются поверх и кликаются.
        MouseArea {
            anchors.fill: parent
        }

        // Верхняя панель статуса: отсутствие контроллера (офлайн-режим).
        Rectangle {
            id: statusBar
            z: 2
            visible: backend.plcOffline
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 110
            color: Qt.rgba(0, 0, 0, 0.78)

            Text {
                id: offlineWarn
                anchors.left: parent.left
                anchors.leftMargin: 30
                anchors.verticalCenter: parent.verticalCenter
                text: I18n.tr("НЕТ СВЯЗИ С ОБОРУДОВАНИЕМ")
                color: "#ff4040"
                font.family: I18n.fontFamily
                font.pixelSize: themeItem.fontSize
                font.bold: true
            }
        }

        // Явная подсказка при входе в ЛК с нулевым балансом — вместо
        // «пустого» экрана пользователь видит понятную причину.
        Text {
            id: noFundsHint
            visible: container.isWaiting && backend.hasCurrentUser && backend.balance === 0
            anchors.horizontalCenter: parent.horizontalCenter
            // Под бейджем кабинета / под предупреждением об офлайне.
            anchors.top: lkBadge.visible ? lkBadge.bottom : (statusBar.visible ? statusBar.bottom : parent.top)
            anchors.topMargin: 12
            width: parent.width - 60
            z: 3
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: I18n.tr("НЕДОСТАТОЧНО СРЕДСТВ · ПОПОЛНИТЕ БАЛАНС")
            color: "#ff4040"
            font.family: I18n.fontFamily
            font.pointSize: themeItem.fontSize + 4
            font.bold: true
        }

        // Признак выполненного входа в ЛК. Раньше заставка ожидания закрывала
        // все индикаторы кабинета, и при нулевом балансе казалось, что вход
        // не состоялся. Теперь видим «вы в кабинете» и баланс всегда.
        Rectangle {
            id: lkBadge
            visible: backend.hasCurrentUser
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: statusBar.visible ? statusBar.height + 10 : 10
            width: parent.width - 60
            height: 110
            radius: 16
            color: Qt.rgba(0, 0, 0, 0.55)
            border.color: themeItem.accentColor
            border.width: 3
            z: 3

            Text {
                anchors.left: parent.left
                anchors.right: exitLkBtn.left
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 20
                anchors.rightMargin: 10
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: I18n.tr("ВЫ В ЛИЧНОМ КАБИНЕТЕ") + " · "
                      + I18n.tr("БАЛАНС") + " " + backend.balance + " ₽"
                color: themeItem.accentColor
                font.family: I18n.fontFamily
                font.pixelSize: themeItem.fontSize + 6
                font.bold: true
            }

            // Выход из аккаунта доступен даже при нулевом балансе —
            // остальные сервисные кнопки под заставкой не видны.
            ProgramButton {
                id: exitLkBtn
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.rightMargin: 16
                width: 180
                height: parent.height - 24
                text: I18n.tr("ВЫЙТИ")
                centerText: true
                prog_name.font.pointSize: themeItem.fontSize
                onButtonClicked: backend.logout()
            }
        }

        // Фиксированная высота: заставка теперь во всю высоту под шапкой,
        // но кнопки остаются большими и не залезают под статус/подсказку.
        property real splashBtnHeight: Constants.height / 3

        Column {
            anchors.centerIn: parent
            spacing: 24
            width: parent.width / 10 * 9

            Row {
                spacing: 24
                width: parent.width

                ProgramButton {
                    id: splash_pay
                    darkTheme: container.darkTheme
                    width: (parent.width - 24) / 2
                    height: waitingSplash.splashBtnHeight
                    enableBorder: true
                    iconSource: "qrc:balanceIcon"
                    iconSize: 0.5
                    centerIcon: true
                    text: ""

                    onButtonClicked: backend.requestPayment()

                    Text {
                        horizontalAlignment: Text.AlignHCenter
                        text: I18n.tr("ОПЛАТИТЬ")
                        color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                        font.family: I18n.fontFamily
                        font.pointSize: themeItem.fontSize + 4
                        font.weight: themeItem.fontWeight
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        anchors.bottomMargin: 32
                        verticalAlignment: Text.AlignBottom
                    }
                }

                ProgramButton {
                    id: splash_gates
                    darkTheme: container.darkTheme
                    width: (parent.width - 24) / 2
                    height: waitingSplash.splashBtnHeight
                    enableBorder: true
                    // Был пустой — на второй кнопке ворот не было лого.
                    iconSource: "qrc:gateIcon"
                    iconSize: 0.44
                    centerIcon: true
                    text: ""

                    onButtonClicked: {
                        splash_gates.checked = true
                        splash_gates_timer.restart()
                        backend.openGates()
                    }

                    Text {
                        horizontalAlignment: Text.AlignHCenter
                        text: I18n.tr("ОТКРЫТЬ\nВОРОТА")
                        color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                        font.family: I18n.fontFamily
                        font.pointSize: themeItem.fontSize + 4
                        font.weight: themeItem.fontWeight
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        anchors.bottomMargin: 32
                        verticalAlignment: Text.AlignBottom
                    }
                }
            }

            Row {
                spacing: 24
                width: parent.width

                ProgramButton {
                    id: splash_instruction
                    darkTheme: container.darkTheme
                    width: (parent.width - 24) / 2
                    height: waitingSplash.splashBtnHeight
                    enableBorder: true
                    iconSource: "qrc:instructionIcon"
                    iconSize: 0.48
                    centerIcon: true
                    text: ""

                    onButtonClicked: backend.showInstruction()

                    Text {
                        horizontalAlignment: Text.AlignHCenter
                        text: I18n.tr("ИНСТРУКЦИЯ")
                        color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                        font.family: I18n.fontFamily
                        font.pointSize: themeItem.fontSize + 4
                        font.weight: themeItem.fontWeight
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        anchors.bottomMargin: 32
                        verticalAlignment: Text.AlignBottom
                    }
                }

                ProgramButton {
                    id: splash_login
                    darkTheme: container.darkTheme
                    width: (parent.width - 24) / 2
                    height: waitingSplash.splashBtnHeight
                    enableBorder: true
                    iconSource: "qrc:loginIcon"
                    iconSize: 0.48
                    centerIcon: true
                    text: ""

                    // Если уже вошли — кабинет открывается сразу (история),
                    // а не форма повторного логина. При нулевом балансе это
                    // единственный способ попасть в ЛК.
                    onButtonClicked: {
                        if (backend.hasCurrentUser)
                            backend.requestHistory()
                        else
                            backend.showLogin()
                    }

                    Text {
                        horizontalAlignment: Text.AlignHCenter
                        text: I18n.tr("ЛИЧНЫЙ\nКАБИНЕТ")
                        color: parent.checked ? themeItem.buttonActiveTextColor : themeItem.buttonTextColor
                        font.family: I18n.fontFamily
                        font.pointSize: themeItem.fontSize + 4
                        font.weight: themeItem.fontWeight
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        anchors.bottomMargin: 32
                        verticalAlignment: Text.AlignBottom
                    }
                }
            }
        }

    Timer {
        id: splash_gates_timer
        interval: 2000
        onTriggered: splash_gates.checked = false
    }

    Timer {
        id: gates_btn_timer
        interval: 2000
        onTriggered: gates_btn.checked = false
    }
}
}

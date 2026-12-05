import QtQuick 2.15
import QtQuick.Controls 2.5
import IPS4MCO 1.0

//import QtGraphicalEffects 1.0
Item {
    property bool darkTheme: true
    Theme {
        id: themeItem
        dark: darkTheme
    }

    id: content
    width: Constants.width
    height: Constants.height
    property alias label: label
    property alias code: code

    Rectangle {
        anchors.fill: parent
        color: themeItem.appBackground
    }

    Image {
        id: error_icon
        //z: 0
        //asynchronous: true
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 150

        source: "qrc:error_icon"
    }

    Label {
        id: label
        anchors.top: parent.top
        anchors.topMargin: error_icon.width + error_icon.y + 100
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: 0
        horizontalAlignment: Text.AlignHCenter
        font.pixelSize: 80
        color: themeItem.textColor          // ← из темы
        font.weight: Font.ExtraBold

        text: I18n.tr("СИСТЕМА\nНЕ ОБСЛУЖИВАЕТСЯ")
    }

    Text {
        id: code
        anchors.top: parent.top
        anchors.topMargin: error_icon.width + error_icon.y + 400
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: 0
        horizontalAlignment: Text.AlignHCenter
        font.pixelSize: 48
        color: themeItem.textColor          // ← из темы
        font.weight: Font.ExtraBold

        text: I18n.tr("Код: ")
    }
}

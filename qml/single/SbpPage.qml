import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Dialogs
import QtQuick.Controls.Material 2.15
import QtWebView 1.15
import IPS4MCO 1.0
import YooMoney 1.0
import QtQuick.VirtualKeyboard 2.4
import QtWebEngine 1.10

Item {
    property bool darkTheme: true
    Theme {
        id: themeItem
        dark: darkTheme
    }

    id: root
    width: Constants.width
    height: Constants.height

    function resetStackView() {
        stackView.clear(StackView.Immediate)
        stackView.push(mainPage)
    }

    InputPanel {
        id: keyboard
        z: 1000
        visible: Qt.inputMethod.visible
        width: Constants.width
        height: Constants.height
    }

    Rectangle {
        id: container
        anchors.fill: parent
        color: themeItem.appBackground

        YooMoneyQRHandler {
            id: handler
        }

        StackView {
            id: stackView
            anchors.fill: parent
            initialItem: mainPage
        }

        Component {
            id: mainPage
            Rectangle {
                color: themeItem.appBackground

                property real currentAmount: 50

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 20
                    spacing: 20

                    RowLayout {
                        Layout.alignment: Qt.AlignRight
                        ProgramButton {
                            id: spb_back_btn
                            text: "Назад"
                            centerText: true
                            width: 240
                            height: 100
                            prog_name.font.pointSize: 38
                            onButtonClicked: backend.showPSection()
                        }
                    }

                    Label {
                        text: "Выберите сумму пополнения"
                        color: themeItem.textColor // ← из темы
                        font.pointSize: 38
                        Layout.alignment: Qt.AlignHCenter
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 20
                        rowSpacing: 20

                        // Фиксированные суммы
                        Repeater {
                            model: [50, 100, 200, 300]
                            ProgramButton {
                                text: modelData + " ₽"
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                prog_name.font.pointSize: 36
                                onButtonClicked: currentAmount = modelData
                            }
                        }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 40

                        ProgramButton {
                            text: "-10"
                            width: 200
                            height: 100
                            prog_name.font.pointSize: 36
                            onButtonClicked: {
                                currentAmount = Math.max(0, currentAmount - 10)
                            }
                        }

                        Label {
                            id: currentAmountLabel
                            text: "Текущая сумма: " + currentAmount.toFixed(
                                      2) + " ₽"
                            color: themeItem.textColor // ← из темы
                            font.pointSize: 32
                            Layout.alignment: Qt.AlignHCenter
                        }

                        ProgramButton {
                            text: "+10"
                            width: 200
                            height: 100
                            prog_name.font.pointSize: 36
                            onButtonClicked: currentAmount += 10
                        }
                    }

                    ProgramButton {
                        text: "Оплатить"
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 400
                        Layout.preferredHeight: 100
                        prog_name.font.pointSize: 36
                        onButtonClicked: {
                            handler.createPayment(
                                currentAmount.toFixed(2),
                                "Платёж на " + currentAmount.toFixed(0))
                        }
                    }
                }
            }
        }

        Component {
            id: paymentPage
            Rectangle {
                id: payRoot
                color: themeItem.appBackground

                // QR, извлечённый со страницы оплаты (data:URL).
                // Пусто = показываем страницу ЮMoney как есть (фолбэк).
                property string nativeQrData: ""
                property int qrTries: 0

                // Десктопный UA: страница ЮMoney сразу показывает QR СБП.
                // Мобильная версия вместо QR показывает список способов оплаты —
                // её терминал получал до этого.
                WebEngineProfile {
                    id: sbpProfile
                    httpUserAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
                }

                // Ищем на странице img/canvas/svg с QR (по классу с "qr",
                // иначе — самый большой элемент) и возвращаем как data:URL.
                // ВАЖНО: ЮMoney часто кладёт QR в <img src="blob:..."> — Qt Image
                // такой src не грузит, поэтому перерисовываем в canvas -> PNG data:URL.
                property string extractQrScript: "
(function(){
    var MIN=120;
    function imgToData(el){
        try{
            var src=el.src||'';
            if(src.indexOf('data:image/')===0) return src;
            var w=el.naturalWidth||el.width||0, h=el.naturalHeight||el.height||0;
            if(!w||!h) return '';
            var c=document.createElement('canvas');
            c.width=w; c.height=h;
            c.getContext('2d').drawImage(el,0,0);
            return c.toDataURL('image/png');
        }catch(e){ return ''; }
    }
    function pick(el){
        if(!el) return '';
        try{
            if(el.tagName==='IMG') return imgToData(el);
            if(el.tagName==='CANVAS') return el.toDataURL('image/png');
            if((''+el.tagName).toLowerCase()==='svg'){
                var s=new XMLSerializer().serializeToString(el);
                return 'data:image/svg+xml;base64,'+btoa(unescape(encodeURIComponent(s)));
            }
        }catch(e){}
        return '';
    }
    function bigEnough(el){
        var w=(el.naturalWidth||el.width||el.clientWidth||0);
        var h=(el.naturalHeight||el.height||el.clientHeight||0);
        return w>=MIN&&h>=MIN;
    }
    var scope=document.querySelector('[class*=\"qr\" i],[id*=\"qr\" i]');
    if(scope){
        var cands=scope.querySelectorAll('img,canvas,svg');
        for(var i=0;i<cands.length;i++){
            if(!bigEnough(cands[i])) continue;
            var r=pick(cands[i]);
            if(r) return r;
        }
    }
    var els=document.querySelectorAll('img,canvas,svg');
    var best='',bestSize=0;
    for(var j=0;j<els.length;j++){
        var el=els[j];
        var cls=(''+((el.className&&el.className.baseVal!==undefined)?el.className.baseVal:el.className||'')).toLowerCase();
        var sz=(el.width||el.clientWidth||0)*(el.height||el.clientHeight||0);
        var r2=pick(el);
        if(r2 && (cls.indexOf('qr')>-1) && bigEnough(el)) return r2;
        if(r2 && sz>bestSize){ best=r2;bestSize=sz; }
    }
    return best;
})()"

                function tryExtractQr() {
                    if (nativeQrData !== "")
                        return
                    qrTries++
                    if (qrTries > 15) {
                        qrPoll.stop()
                        return
                    }
                    webView.runJavaScript(extractQrScript, function (result) {
                        // Принимаем только настоящий data:URL — blob:/https:
                        // Qt Image всё равно не отрисует.
                        if (result && result.length > 0
                                && result.indexOf("data:image/") === 0) {
                            nativeQrData = result
                            qrDecodeWatch.restart()
                            qrPoll.stop()
                        }
                    })
                }

                Timer {
                    id: qrDecodeWatch
                    interval: 15000
                    repeat: false
                    onTriggered: {
                        if (payRoot.nativeQrData !== ""
                                && qrImage.status !== Image.Ready) {
                            console.log("QR image did not decode in 15s, fallback to WebEngineView")
                            payRoot.nativeQrData = ""
                        }
                    }
                }

                Timer {
                    id: qrPoll
                    interval: 1000
                    repeat: true
                    onTriggered: payRoot.tryExtractQr()
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10

                    // Нативный большой QR — на весь экран, как просил босс
                    Item {
                        visible: payRoot.nativeQrData !== ""
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        Rectangle {
                            id: qrCard
                            // QR уменьшен в ~1.5 раза по просьбе босса
                            width: (Math.min(parent.width, parent.height) - 40) * 0.66
                            height: width
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: -60
                            radius: 24
                            color: "#ffffff"

                            Image {
                                id: qrImage
                                anchors.fill: parent
                                anchors.margins: 24
                                // ВАЖНО: payRoot — это id, он виден напрямую.
                                // Старый код писал parent.parent.payRoot...,
                                // из-за чего source был пустым и экран был белым.
                                source: payRoot.nativeQrData
                                fillMode: Image.PreserveAspectFit
                                cache: false
                                // Если data:URL вдруг не декодируется —
                                // откатываемся на встроенную страницу ЮMoney.
                                onStatusChanged: {
                                    if (qrImage.status === Image.Error) {
                                        console.log("QR image decode failed, fallback to WebEngineView")
                                        payRoot.nativeQrData = ""
                                    }
                                }
                            }
                        }

                        Text {
                            anchors.top: qrCard.bottom
                            anchors.topMargin: 40
                            anchors.horizontalCenter: parent.horizontalCenter
                            // Без явной ширины Text рендерится одной строкой
                            // и обрезается по краям экрана (жалоба босса 01.12).
                            width: parent.width - 40
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: "ОТСКАНИРУЙТЕ QR-КОД В ПРИЛОЖЕНИИ БАНКА"
                            color: themeItem.textColor
                            font.pointSize: 30
                            font.bold: true
                        }
                    }

                    WebEngineView {
                        id: webView
                        profile: sbpProfile
                        visible: payRoot.nativeQrData === ""
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        url: handler.confirmationUrl
                        onLoadingChanged: function (loadRequest) {
                            console.log("WebEngineView loading:",
                                        loadRequest.url, "status:",
                                        loadRequest.status)
                            if (loadRequest.status === WebEngineView.LoadSucceededStatus) {
                                payRoot.qrTries = 0
                                qrPoll.restart()
                            }
                            if (loadRequest.status === WebEngineView.LoadFailed) {
                                qrPoll.stop()
                                errorDialog.text = "Ошибка загрузки страницы: "
                                        + loadRequest.errorString
                                errorDialog.open()
                                stackView.pop()
                            }
                        }
                        onJavaScriptConsoleMessage: {
                            console.log("JS Message:", message, "Source:",
                                        sourceID, "Line:", lineNumber)
                        }
                    }

                    ProgramButton {
                        text: "Вернуться"
                        Layout.fillWidth: true
                        Layout.preferredHeight: 90
                        prog_name.font.pointSize: 32
                        onButtonClicked: backend.showPSection()
                    }
                }
            }
        }

        Dialog {
            id: errorDialog
            title: "Ошибка"
            anchors.centerIn: parent
            modal: true

            Label {
                id: errorText
                text: ""
                color: themeItem.textColor
            }

            standardButtons: Dialog.Ok
            onAccepted: close()
        }

        Connections {
            target: handler
            function onErrorOccurred(error) {
                errorDialog.text = "Ошибка: " + error
                errorDialog.open()
            }
            function onConfirmationUrlReceived(paymentId, url) {
                stackView.push(paymentPage)
            }
            function onSuccessPayment(value) {
                backend.successPay(value)
            }
        }
    }
}

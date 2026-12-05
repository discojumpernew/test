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

    // Выход из оплаты — всё завершаем сразу: умерщвляем curl, чистим
    // очередь, останавливаем таймеры и сбрасываем стек. Иначе следующий
    // платёж получает запоздавший confirmationUrl предыдущего.
    function cancelPayment() {
        handler.cancelAll()
        errorDialog.close()
        Qt.inputMethod.hide()
        resetStackView()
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
                            text: I18n.tr("Назад")
                            centerText: true
                            width: 240
                            height: 100
                            prog_name.font.pointSize: 38
                            onButtonClicked: backend.showPSection()
                        }
                    }

                    Label {
                        text: I18n.tr("Выберите сумму пополнения")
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
                            text: I18n.tr("Текущая сумма: ") + currentAmount.toFixed(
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
                        text: I18n.tr("Оплатить")
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 400
                        Layout.preferredHeight: 100
                        prog_name.font.pointSize: 36
                        onButtonClicked: {
                            // Один активный платёж: новый запрос не должен
                            // пересекаться с предыдущим (причина «через раз»).
                            handler.cancelAll()
                            handler.createPayment(
                                currentAmount.toFixed(2),
                                I18n.tr("Платёж на ") + currentAmount.toFixed(0))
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

                // === СОСТОЯНИЕ ЗАГРУЗКИ QR (v1.2.27) ===
                // "loading"  — показываем экран ожидания, страница грузится под ним;
                // "ready"    — QR получен И реально декодирован Image;
                // "fallback" — показываем страницу ЮMoney как есть.
                // Раньше QR показывали сразу после runJavaScript, пока Image ещё
                // был в статусе Loading: белый квадрат, а WebEngineView уже был
                // скрыт и больше не грузился. Отсюда «через раз».
                property string qrPhase: "loading"
                property string confirmationUrl: ""
                property string pendingQrData: ""  // кандидат на проверку
                property string nativeQrData: ""   // проверенный, готовый QR
                property string failedQrData: ""   // data:URL, который не декодировался
                property bool qrBusy: false        // защита от гонки runJavaScript
                property int busyTicks: 0
                property int qrTries: 0
                property int reloadTries: 0
                property string loadHint: "Готовим QR-код…"

                // Десктопный UA: страница ЮMoney сразу показывает QR СБП.
                // Мобильная версия вместо QR показывает список способов оплаты.
                WebEngineProfile {
                    id: sbpProfile
                    httpUserAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
                }

                // Ищем на странице img/canvas/svg с QR (по классу с "qr",
                // иначе — самый большой подходящий элемент) и возвращаем data:URL.
                // ВАЖНО: ЮMoney часто кладёт QR в <img src="blob:..."> — Qt Image
                // такой src не грузит, поэтому перерисовываем в canvas -> PNG data:URL.
                property string extractQrScript: "
(function(){
    var MIN=120;
    function dim(el){
        return { w:(el.naturalWidth||el.width||el.clientWidth||0),
                 h:(el.naturalHeight||el.height||el.clientHeight||0) };
    }
    function imgToData(el){
        try{
            // Недогруженную картинку не берём: naturalWidth будет 0,
            // canvas даст пустой PNG и QR «не прогрузится».
            if(el.tagName==='IMG' && !el.complete) return '';
            var src=el.src||'';
            if(src.indexOf('data:image/')===0) return src;
            var d=dim(el);
            if(!d.w||!d.h) return '';
            var c=document.createElement('canvas');
            c.width=d.w; c.height=d.h;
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
        var d=dim(el);
        return d.w>=MIN&&d.h>=MIN;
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
        if(!bigEnough(el)) continue;
        var cls=(''+((el.className&&el.className.baseVal!==undefined)?el.className.baseVal:el.className||'')).toLowerCase();
        var d=dim(el);
        var sz=d.w*d.h;
        var r2=pick(el);
        if(r2 && (cls.indexOf('qr')>-1)) return r2;
        if(r2 && sz>bestSize){ best=r2;bestSize=sz; }
    }
    return best;
})()"

                // Перезагрузка страницы вместо «залипания» на пустом QR.
                function requestReload(reason) {
                    if (payRoot.qrPhase === "ready")
                        return
                    if (payRoot.reloadTries >= 2) {
                        // Не показываем ошибку и не закрываем экран: даём
                        // страницу ЮMoney как есть — QR там тоже есть.
                        payRoot.qrPhase = "fallback"
                        qrPoll.stop()
                        qrStallWatch.stop()
                        console.log("QR fallback, reason:", reason)
                        return
                    }
                    payRoot.reloadTries++
                    payRoot.qrTries = 0
                    payRoot.busyTicks = 0
                    payRoot.qrBusy = false
                    payRoot.pendingQrData = ""
                    payRoot.failedQrData = ""
                    payRoot.loadHint = "Обновляем страницу оплаты… (попытка "
                            + (payRoot.reloadTries + 1) + ")"
                    console.log("QR reload:", reason)
                    webView.reload()
                    qrStallWatch.restart()
                    qrPoll.restart()
                }

                function tryExtractQr() {
                    if (payRoot.qrPhase !== "loading")
                        return
                    if (payRoot.pendingQrData !== "")
                        return
                    // Один runJavaScript за раз: иначе callback'и накладываются
                    // и результат теряется — ещё одна причина «через раз».
                    if (payRoot.qrBusy) {
                        payRoot.busyTicks++
                        if (payRoot.busyTicks > 10) {
                            payRoot.qrBusy = false
                            payRoot.busyTicks = 0
                        }
                        return
                    }
                    payRoot.busyTicks = 0
                    if (payRoot.qrTries >= 60) {
                        payRoot.requestReload("no QR found in time")
                        return
                    }
                    payRoot.qrTries++
                    payRoot.qrBusy = true
                    webView.runJavaScript(payRoot.extractQrScript, function (result) {
                        payRoot.qrBusy = false
                        if (payRoot.qrPhase !== "loading")
                            return
                        // Принимаем только настоящий, достаточно длинный data:URL.
                        // blob:/https: Qt Image всё равно не отрисует.
                        if (!result || result.length < 100
                                || result.indexOf("data:image/") !== 0
                                || result === payRoot.failedQrData) {
                            return
                        }
                        // НЕ показываем сразу: qrProbe сначала проверит декодирование.
                        payRoot.pendingQrData = result
                    })
                }

                // Скрытый пробник: гарантирует, что data:URL реально декодирован
                // ДО показа QR и ДО скрытия WebEngineView.
                Image {
                    id: qrProbe
                    visible: true
                    width: 1
                    height: 1
                    opacity: 0
                    z: -1
                    source: payRoot.pendingQrData
                    cache: false
                    fillMode: Image.PreserveAspectFit
                    onStatusChanged: {
                        if (qrProbe.status === Image.Ready
                                && payRoot.pendingQrData !== "") {
                            payRoot.nativeQrData = payRoot.pendingQrData
                            payRoot.qrPhase = "ready"
                            qrPoll.stop()
                            qrStallWatch.stop()
                            console.log("QR ready, decoded after",
                                        payRoot.qrTries, "attempts")
                        } else if (qrProbe.status === Image.Error) {
                            console.log("QR candidate decode failed, keep searching")
                            payRoot.failedQrData = payRoot.pendingQrData
                            payRoot.pendingQrData = ""
                        }
                    }
                }

                Timer {
                    id: qrPoll
                    interval: 400
                    repeat: true
                    onTriggered: payRoot.tryExtractQr()
                }

                Timer {
                    id: qrStallWatch
                    interval: 15000
                    repeat: false
                    onTriggered: {
                        if (payRoot.qrPhase === "loading")
                            payRoot.requestReload("stall watchdog")
                    }
                }

                Component.onDestruction: {
                    qrPoll.stop()
                    qrStallWatch.stop()
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10

                    // Нативный большой QR — на весь экран, как просил босс.
                    // Виден ТОЛЬКО когда картинка уже декодирована.
                    Item {
                        visible: payRoot.qrPhase === "ready"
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
                                source: payRoot.nativeQrData
                                fillMode: Image.PreserveAspectFit
                                cache: false
                                onStatusChanged: {
                                    if (qrImage.status === Image.Error) {
                                        // Пробник уже доказал, что data:URL
                                        // декодируется. Если всё же ошибка —
                                        // показываем страницу ЮMoney, где QR
                                        // есть в любом случае. Без вечного цикла.
                                        console.log("QR view decode failed, fallback")
                                        payRoot.qrPhase = "fallback"
                                        qrPoll.stop()
                                        qrStallWatch.stop()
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
                            text: I18n.tr("ОТСКАНИРУЙТЕ QR-КОД В ПРИЛОЖЕНИИ БАНКА")
                            color: themeItem.textColor
                            font.pointSize: 30
                            font.bold: true
                        }
                    }

                    WebEngineView {
                        id: webView
                        profile: sbpProfile
                        // ВАЖНО: во время загрузки и в fallback страница ДОЛЖНА
                        // оставаться видимой, иначе Chromium останавливает
                        // рендеринг/JS и QR никогда не появится.
                        visible: payRoot.qrPhase !== "ready"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        url: payRoot.confirmationUrl !== ""
                             ? payRoot.confirmationUrl : handler.confirmationUrl
                        onLoadingChanged: function (loadRequest) {
                            console.log("WebEngineView loading:",
                                        loadRequest.url, "status:",
                                        loadRequest.status)
                            if (loadRequest.status === WebEngineView.LoadStartedStatus) {
                                payRoot.qrBusy = false
                                payRoot.busyTicks = 0
                                payRoot.loadHint = "Загружаем страницу оплаты…"
                                qrPoll.restart()
                                qrStallWatch.restart()
                            } else if (loadRequest.status === WebEngineView.LoadSucceededStatus) {
                                payRoot.qrTries = 0
                                payRoot.qrBusy = false
                                payRoot.loadHint = "Готовим QR-код…"
                                qrPoll.restart()
                                qrStallWatch.restart()
                                // Первая попытка — сразу, не ждём 400 мс.
                                payRoot.tryExtractQr()
                            } else if (loadRequest.status === WebEngineView.LoadFailedStatus) {
                                // Раньше здесь было WebEngineView.LoadFailed —
                                // несуществующий enum, ошибки молча игнорировались.
                                payRoot.requestReload("load failed: "
                                                      + loadRequest.errorString)
                            }
                        }
                        onJavaScriptConsoleMessage: {
                            console.log("JS Message:", message, "Source:",
                                        sourceID, "Line:", lineNumber)
                        }
                    }

                    ProgramButton {
                        text: I18n.tr("Вернуться")
                        Layout.fillWidth: true
                        Layout.preferredHeight: 90
                        prog_name.font.pointSize: 32
                        onButtonClicked: backend.showPSection()
                    }
                }

                // === ЭКРАН ЗАГРУЗКИ ===
                // Перекрывает страницу, пока QR не готов. Страница при этом
                // продолжает грузиться (она видима под этим слоем).
                Rectangle {
                    id: loadingOverlay
                    anchors.fill: parent
                    z: 10
                    visible: payRoot.qrPhase === "loading"
                    color: themeItem.appBackground

                    Item {
                        id: loadingBox
                        anchors.centerIn: parent
                        width: Math.min(parent.width - 40, 760)
                        height: 420

                        BusyIndicator {
                            id: spinner
                            running: true
                            width: 140
                            height: 140
                            anchors.top: parent.top
                            anchors.horizontalCenter: parent.horizontalCenter
                            Material.accent: "#ffffff"
                        }

                        Text {
                            id: loadingTitle
                            anchors.top: spinner.bottom
                            anchors.topMargin: 20
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: I18n.tr("ГОТОВИМ QR-КОД")
                            color: themeItem.textColor
                            font.pointSize: 40
                            font.bold: true
                        }

                        Text {
                            id: loadingHint
                            anchors.top: loadingTitle.bottom
                            anchors.topMargin: 14
                            width: parent.width
                            wrapMode: Text.WordWrap
                            horizontalAlignment: Text.AlignHCenter
                            text: payRoot.loadHint
                            color: themeItem.textColor
                            font.pointSize: 26
                        }

                        ProgramButton {
                            text: I18n.tr("Отмена")
                            width: 300
                            height: 90
                            anchors.top: loadingHint.bottom
                            anchors.topMargin: 28
                            anchors.horizontalCenter: parent.horizontalCenter
                            prog_name.font.pointSize: 30
                            onButtonClicked: backend.showPSection()
                        }
                    }
                }

                // Мягкий режим: QR не удалось вытащить — показываем саму
                // страницу ЮMoney (там QR тоже есть), без ошибки и без попа.
                Text {
                    visible: payRoot.qrPhase === "fallback"
                    anchors.top: parent.top
                    anchors.topMargin: 12
                    anchors.horizontalCenter: parent.horizontalCenter
                    z: 10
                    width: parent.width - 60
                    wrapMode: Text.WordWrap
                    horizontalAlignment: Text.AlignHCenter
                    text: I18n.tr("ОТСКАНИРУЙТЕ QR-КОД НА ЭКРАНЕ")
                    color: themeItem.textColor
                    font.pointSize: 28
                    font.bold: true
                }
            }
        }

        Dialog {
            id: errorDialog
            title: I18n.tr("Ошибка")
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
                // Раньше писали в errorDialog.text — у Dialog нет такого
                // свойства, сообщение терялось, а QML ругался в консоль.
                errorText.text = I18n.tr("Ошибка: ") + error
                errorDialog.open()
            }
            function onConfirmationUrlReceived(paymentId, url) {
                // Чистим стек: старые экраны оплаты оставляли живые
                // WebEngineView и таймеры, которые мешали новому QR.
                stackView.clear(StackView.Immediate)
                stackView.push(paymentPage, { "confirmationUrl": url })
            }
            function onSuccessPayment(value) {
                backend.successPay(value)
            }
        }
    }
}

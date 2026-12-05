import QtQuick 2.15
import IPS4MCO 1.0

QtObject {
    id: theme

    // false = светлая, true = тёмная
    property bool dark: true

    // Дизайн интерфейса:
    //   "legacy"  — классика самой первой версии (чёрный + серо-голубые кнопки)
    //   "classic" — текущая классика (тёмно-синий + бирюза)
    //   "duck"    — новый дизайн с уткой
    readonly property string design: (typeof backend !== "undefined" && backend.designTheme !== undefined) ? backend.designTheme : "classic"
    readonly property bool isDuck: design === "duck"
    readonly property bool isLegacy: design === "legacy"

    // === ШРИФТ ===
    // Китайский требует системный шрифт Windows — в TerminatorGenisys иероглифов нет.
    readonly property string fontFamily: I18n.language === "zh" ? "Microsoft YaHei" : "Arial Narrow"
    readonly property int fontWeight: Font.Normal
    readonly property int fontSize: Constants.res1920_1080 ? 32 : 20
    readonly property int fontSizeSmall: Constants.res1920_1080 ? 24 : 20
    readonly property int fontSizeLarge: Constants.res1920_1080 ? 74 : 60

    // === ФОН ПРИЛОЖЕНИЯ ===
    readonly property color appBackground: dark ? (isLegacy ? "#000000" : (isDuck ? "#0d0a04" : "#060a0d"))
                                                : (isDuck ? "#eef7ff" : "#e8edf1")

    // === ФОН КНОПОК ===
    readonly property color buttonTopBackground: dark ? (isLegacy ? "#5d7281" : (isDuck ? "#2e2618" : "#222a30"))
                                                      : (isDuck ? "#fffdf5" : "#f8fafb")
    readonly property color buttonBottomBackground: dark ? (isLegacy ? "#0a141b" : (isDuck ? "#171208" : "#0c1115"))
                                                         : (isDuck ? "#f6ecd2" : "#d9e1e7")

    readonly property color buttonTopColor: buttonTopBackground
    readonly property color buttonBottomColor: buttonBottomBackground

    // === РАМКА КНОПОК (градиент) ===
    readonly property color buttonBorderTopColor: dark ? (isLegacy ? "#738490" : (isDuck ? "#4d3d1e" : "#39434b"))
                                                       : (isDuck ? "#ffe9a8" : "#f0f4f6")
    readonly property color buttonBorderBottomColor: dark ? (isLegacy ? "#00e3f2" : (isDuck ? "#ffb340" : "#00e3f2"))
                                                          : (isDuck ? "#ffb340" : "#64eef9")

    // === ПОЛОСКИ ===
    readonly property color lineColor: dark ? (isDuck ? "#ffb340" : "#7bdafa")
                                            : (isDuck ? "#ffb340" : "#74ccf6")

    // === ТЕКСТ "Self Service" ===
    readonly property color titleColor: dark ? "#ffffff"
                                             : (isDuck ? "#1d3557" : "#0a0a0a")

    // === ОБЫЧНЫЙ ТЕКСТ ===
    readonly property color textColor: dark ? (isLegacy ? "#acb6c0" : "#c3ccd4")
                                            : (isDuck ? "#243b4a" : "#16181a")

    // === ТЕКСТ НА КНОПКАХ ===
    readonly property color buttonTextColor: dark ? (isLegacy ? "#acb6c0" : "#d3dce2")
                                                  : (isDuck ? "#243b4a" : "#16181a")

    // === АКЦЕНТ (баланс, время) ===
    readonly property color accentColor: dark ? (isLegacy ? "#acb6c0" : "#ffffff")
                                              : (isDuck ? "#1d3557" : "#0a0a0a")

    // === ВТОРИЧНЫЙ ТЕКСТ ===
    readonly property color secondaryTextColor: dark ? (isLegacy ? "#acb6c0" : "#8b97a1")
                                                     : (isDuck ? "#6b7d8a" : "#555555")

    // === АКТИВНАЯ (нажатая) КНОПКА ===
    readonly property color buttonActiveTop: dark ? (isLegacy ? "#eff5f8" : (isDuck ? "#ffd66b" : "#f8fafb"))
                                                  : (isDuck ? "#ffd66b" : "#222a30")
    readonly property color buttonActiveBottom: dark ? (isLegacy ? "#9aafbe" : (isDuck ? "#ffb340" : "#d9e1e7"))
                                                     : (isDuck ? "#ffb340" : "#0c1115")
    readonly property color buttonActiveTextColor: dark ? (isLegacy ? "#000000" : (isDuck ? "#3a2c00" : "#0a0a0a"))
                                                        : (isDuck ? "#3a2c00" : "#d3dce2")
    readonly property color buttonActiveBorderTop: dark ? (isLegacy ? "#e2e8ec" : (isDuck ? "#ffe9a8" : "#f0f4f6"))
                                                        : (isDuck ? "#ffe9a8" : "#39434b")
    readonly property color buttonActiveBorderBottom: dark ? (isLegacy ? "#64eef9" : (isDuck ? "#e8930f" : "#64eef9"))
                                                           : (isDuck ? "#e8930f" : "#00e3f2")

    // === РАЗДЕЛИТЕЛИ ===
    readonly property color separatorColor: lineColor

    function toggle() {
        dark = !dark
    }
}

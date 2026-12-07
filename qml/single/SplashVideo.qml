import QtQuick 2.15
import QtMultimedia

// Вынесено в отдельный компонент намеренно: если на терминале нет/не грузится
// плагин QtMultimedia, падает ТОЛЬКО этот Loader (статичный фон остаётся),
// а не весь main.qml. Раньше import QtMultimedia прямо в SessionForm.ui.qml
// ломал компиляцию всего QML-дерева → приложение молча не открывалось.
Rectangle {
    id: splash
    anchors.fill: parent
    color: "transparent"
    clip: true
    z: 0

    property bool playing: false

    MediaPlayer {
        id: splashPlayer
        source: "file:///" + applicationDirPath + "/splash.mp4"
        loops: MediaPlayer.Infinite
        audioOutput: AudioOutput { volume: 0 }
    }
    VideoOutput {
        anchors.fill: parent
        source: splashPlayer
        fillMode: VideoOutput.PreserveAspectCrop
        visible: splashPlayer.mediaStatus === MediaPlayer.BufferedMedia
    }
    onPlayingChanged: {
        if (playing) {
            if (splashPlayer.playbackState !== MediaPlayer.PlayingState)
                splashPlayer.play()
        } else {
            splashPlayer.pause()
        }
    }
}

// Pantalla de carga tras iniciar sesión
import QtQuick

Rectangle {
    id: root
    color: "#0B0708"
    property int stage

    onStageChanged: {
        if (stage == 2) introAnimation.running = true
    }

    Image {
        id: logo
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -height * 0.1
        source: "images/fyahos-logo.svg"
        sourceSize.height: Math.min(root.height * 0.32, 420)
        opacity: 0
        OpacityAnimator on opacity { id: introAnimation; running: false; from: 0; to: 1; duration: 900; easing.type: Easing.OutCubic }
    }

    Rectangle {
        id: track
        anchors.top: logo.bottom; anchors.topMargin: 48
        anchors.horizontalCenter: parent.horizontalCenter
        width: 220; height: 4; radius: 2; color: "#2A1A16"
        Rectangle {
            height: parent.height; radius: 2; color: "#E2521F"
            width: parent.width * Math.min(1, root.stage / 6)
            Behavior on width { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }
        }
    }
}

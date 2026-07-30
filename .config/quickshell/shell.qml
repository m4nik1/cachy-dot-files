import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import QtQuick
import QtQuick.Controls

Scope {
    id: root

    property string bluetooth: "󰂲"
    property string network: "󰤮"
    property string codingUsage: "󰚩"
    property string memory: "󰘚"
    property string cpu: "󰍛"
    property var aiUsage: ({
        claude: { active: false, plan: null, tokens_today: null, output_today: null, primary: null, secondary: null },
        codex: { active: false, plan: null, tokens_today: null, primary: null, secondary: null }
    })
    readonly property var mediaPlayer: {
        const players = Mpris.players.values
        return players.find(player => player.isPlaying) || players[0] || null
    }

    function launch(command) {
        Quickshell.execDetached(command)
    }

    function formatTokens(value) {
        if (value === null || value === undefined)
            return "--"
        if (value >= 1000000)
            return (value / 1000000).toFixed(1) + "M"
        if (value >= 1000)
            return (value / 1000).toFixed(1) + "k"
        return Math.round(value).toString()
    }

    function windowName(minutes) {
        if (!minutes)
            return "USAGE WINDOW"
        if (minutes % 10080 === 0)
            return (minutes / 10080) + " WEEK"
        if (minutes % 1440 === 0)
            return (minutes / 1440) + " DAY"
        if (minutes % 60 === 0)
            return (minutes / 60) + " HOUR"
        return minutes + " MIN"
    }

    function resetLabel(epoch) {
        if (!epoch)
            return "reset unknown"
        return "resets " + Qt.formatDateTime(new Date(epoch * 1000), "MMM d, hh:mm AP")
    }

    function formatDuration(seconds) {
        if (!isFinite(seconds) || seconds < 0)
            return "--:--"
        const minutes = Math.floor(seconds / 60)
        const remainder = Math.floor(seconds % 60)
        return minutes + ":" + (remainder < 10 ? "0" : "") + remainder
    }

    function refreshStatus() {
        bluetoothProcess.running = true
        networkProcess.running = true
        codingProcess.running = true
        memoryProcess.running = true
        cpuProcess.running = true
    }

    function applyCodingUsage(text) {
        if (!text || !text.trim())
            return
        try {
            root.aiUsage = JSON.parse(text)
        } catch (error) {
            console.warn("Could not parse coding usage:", error)
        }
        root.codingUsage = "󰚩"
    }

    Process {
        id: bluetoothProcess
        command: ["sh", "-c", "bluetoothctl show 2>/dev/null | grep -q 'Powered: yes' && printf '󰂱' || printf '󰂲'"]
        stdout: StdioCollector { onStreamFinished: root.bluetooth = this.text.trim() || "󰂲" }
    }

    Process {
        id: networkProcess
        command: ["sh", "-c", "nmcli -t -f TYPE,STATE device 2>/dev/null | grep -q '^ethernet:connected' && printf '󰀂' || (nmcli -t -f TYPE,STATE device 2>/dev/null | grep -q '^wifi:connected' && printf '󰤨' || printf '󰤮')"]
        stdout: StdioCollector { onStreamFinished: root.network = this.text.trim() || "󰤮" }
    }

    Process {
        id: codingProcess
        command: ["/home/manik/.config/waybar/scripts/coding-plans-usage.py", "--quickshell"]
        stdout: StdioCollector {
            id: codingOutput
            onStreamFinished: root.applyCodingUsage(codingOutput.text)
        }
    }

    Process {
        id: codingRefreshProcess
        command: ["/home/manik/.config/waybar/scripts/coding-plans-usage.py", "--quickshell", "--refresh"]
        stdout: StdioCollector {
            id: codingRefreshOutput
            onStreamFinished: root.applyCodingUsage(codingRefreshOutput.text)
        }
    }

    Process {
        id: memoryProcess
        command: ["sh", "-c", "free -m | awk '/Mem:/ { printf \"󰘚 %d%%\", $3 * 100 / $2 }'"]
        stdout: StdioCollector { onStreamFinished: root.memory = this.text.trim() || "󰘚" }
    }

    Process {
        id: cpuProcess
        command: ["printf", "󰍛"]
        stdout: StdioCollector { onStreamFinished: root.cpu = this.text.trim() || "󰍛" }
    }

    Timer {
        interval: 5000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refreshStatus()
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: panel
            required property var modelData
            screen: modelData
            implicitHeight: 29
            color: "transparent"

            anchors {
                top: true
                left: true
                right: true
            }

            Item {
                anchors.fill: parent

                Row {
                    id: leftModules
                    anchors.left: parent.left
                    anchors.leftMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    Rectangle {
                        width: 30
                        height: 22
                        radius: 11
                        color: menuArea.containsMouse ? "#171717" : "#111111"
                        border.color: "#1c1c1c"
                        Text { anchors.centerIn: parent; text: "󰣇"; color: "#f2f2f2"; font.pixelSize: 12 }
                        MouseArea {
                            id: menuArea
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: mouse.button === Qt.RightButton
                                ? root.launch(["ghostty"])
                                : root.launch(["rofi", "-show", "drun"])
                        }
                    }

                    Repeater {
                        model: 10
                        Rectangle {
                            required property int index
                            property int workspaceId: index + 1
                            width: 28
                            height: 22
                            radius: 11
                            color: Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.id === workspaceId ? "#1d1d1d" : "#111111"
                            border.color: Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.id === workspaceId ? "#2b2b2b" : "#1c1c1c"
                            opacity: Hyprland.workspaces.values.some(workspace => workspace.id === workspaceId) ? 1 : 0.45
                            Text { anchors.centerIn: parent; text: workspaceId === 10 ? "0" : workspaceId; color: "#eeeeee"; font.pixelSize: 12 }
                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: Hyprland.dispatch("workspace " + parent.workspaceId)
                            }
                        }
                    }

                    Rectangle {
                        width: Math.min(520, Math.max(100, windowTitle.implicitWidth + 24))
                        height: 22
                        radius: 11
                        color: "#111111"
                        border.color: "#1c1c1c"
                        Text {
                            id: windowTitle
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.margins: 12
                            text: Hyprland.activeToplevel ? Hyprland.activeToplevel.title : ""
                            color: "#9f9f9f"
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }
                    }
                }

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.verticalCenter: parent.verticalCenter
                    width: clockText.implicitWidth + 24
                    height: 22
                    radius: 11
                    color: "#111111"
                    border.color: "#1c1c1c"
                    Text {
                        id: clockText
                        anchors.centerIn: parent
                        text: Qt.formatDateTime(clock.date, "dddd hh:mm AP")
                        color: "#eeeeee"
                        font.pixelSize: 12
                    }
                }

                Row {
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    Repeater {
                        model: SystemTray.items
                        Item {
                            required property var modelData
                            width: 22
                            height: 22
                            Image { anchors.centerIn: parent; width: 14; height: 14; source: parent.modelData.icon }
                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                onClicked: mouse => {
                                    if (mouse.button === Qt.RightButton && parent.modelData.hasMenu)
                                        parent.modelData.display(panel, parent.x, parent.y + parent.height)
                                    else if (mouse.button === Qt.MiddleButton)
                                        parent.modelData.secondaryActivate()
                                    else
                                        parent.modelData.activate()
                                }
                            }
                        }
                    }

                    Repeater {
                        model: [
                            { icon: root.bluetooth, action: ["ghostty", "-e", "bluetoothctl"] },
                            { icon: root.network, action: ["ghostty", "-e", "nmtui"] },
                            { icon: root.memory, action: [] },
                            { icon: root.cpu, action: ["ghostty", "-e", "btop"] }
                        ]
                        Rectangle {
                            required property var modelData
                            width: statusText.implicitWidth + 24
                            height: 22
                            radius: 11
                            color: statusArea.containsMouse ? "#171717" : "#111111"
                            border.color: "#1c1c1c"
                            Text { id: statusText; anchors.centerIn: parent; text: parent.modelData.icon; color: "#eeeeee"; font.pixelSize: 12 }
                            MouseArea {
                                id: statusArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: {
                                    if (parent.modelData.action.length > 0)
                                        root.launch(parent.modelData.action)
                                }
                            }
                        }
                    }

                    Rectangle {
                        id: mediaButton
                        width: 34
                        height: 22
                        radius: 11
                        color: mediaArea.containsMouse || mediaPopup.visible ? "#171717" : "#111111"
                        border.color: root.mediaPlayer && root.mediaPlayer.isPlaying ? "#65747d" : "#1c1c1c"

                        Text {
                            anchors.centerIn: parent
                            text: ""
                            color: root.mediaPlayer ? "#eeeeee" : "#687278"
                            font.pixelSize: 10
                        }

                        MouseArea {
                            id: mediaArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: mediaPopup.visible = !mediaPopup.visible
                        }
                    }

                    Rectangle {
                        id: aiButton
                        width: 36
                        height: 22
                        radius: 11
                        color: aiArea.containsMouse || aiPopup.visible ? "#171717" : "#111111"
                        border.color: root.aiUsage.claude.active || root.aiUsage.codex.active ? "#65747d" : "#1c1c1c"

                        Text {
                            anchors.centerIn: parent
                            text: root.codingUsage
                            color: "#eeeeee"
                            font.pixelSize: 12
                        }

                        MouseArea {
                            id: aiArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                if (!aiPopup.visible)
                                    codingProcess.running = true
                                aiPopup.visible = !aiPopup.visible
                            }
                        }
                    }

                    Rectangle {
                        id: volumeButton
                        property var sink: Pipewire.defaultAudioSink
                        width: volumeText.implicitWidth + 24
                        height: 22
                        radius: 11
                        color: volumeArea.containsMouse ? "#171717" : "#111111"
                        border.color: "#1c1c1c"

                        PwObjectTracker {
                            objects: [volumeButton.sink]
                        }

                        Text {
                            id: volumeText
                            anchors.centerIn: parent
                            text: !volumeButton.sink || !volumeButton.sink.audio ? ""
                                : volumeButton.sink.audio.muted ? ""
                                : volumeButton.sink.audio.volume < 0.33 ? ""
                                : volumeButton.sink.audio.volume < 0.67 ? "" : ""
                            color: "#eeeeee"
                            font.pixelSize: 12
                        }

                        MouseArea {
                            id: volumeArea
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton && volumeButton.sink && volumeButton.sink.audio)
                                    volumeButton.sink.audio.muted = !volumeButton.sink.audio.muted
                                else
                                    mixer.visible = !mixer.visible
                            }
                            onWheel: wheel => {
                                if (!volumeButton.sink || !volumeButton.sink.audio)
                                    return
                                const next = Math.max(0, Math.min(1.5, volumeButton.sink.audio.volume + wheel.angleDelta.y / 1200))
                                volumeButton.sink.audio.volume = next
                            }
                        }
                    }
                }
            }

            PopupWindow {
                id: mediaPopup
                anchor.item: mediaButton
                anchor.edges: Edges.Bottom | Edges.Right
                anchor.gravity: Edges.Bottom | Edges.Left
                anchor.margins.top: 6
                visible: false
                grabFocus: true
                implicitWidth: 390
                implicitHeight: 244

                Timer {
                    interval: 1000
                    running: mediaPopup.visible && root.mediaPlayer && root.mediaPlayer.isPlaying
                    repeat: true
                    triggeredOnStart: true
                    onTriggered: {
                        if (root.mediaPlayer)
                            root.mediaPlayer.positionChanged()
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    color: "#101416"
                    border.color: "#747c80"
                    border.width: 2
                    radius: 4

                    Column {
                        anchors.fill: parent
                        anchors.margins: 22
                        spacing: 13

                        Row {
                            spacing: 14

                            Rectangle {
                                width: 42
                                height: 42
                                radius: 4
                                color: "#cad5df"
                                Image {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    source: root.mediaPlayer ? root.mediaPlayer.trackArtUrl : ""
                                    fillMode: Image.PreserveAspectCrop
                                    visible: status === Image.Ready
                                }
                                Text {
                                    anchors.centerIn: parent
                                    text: ""
                                    color: "#101416"
                                    font.pixelSize: 18
                                    visible: !parent.children[0].visible
                                }
                            }

                            Column {
                                width: 286
                                spacing: 3
                                Text {
                                    text: root.mediaPlayer ? (root.mediaPlayer.trackTitle || "Unknown track") : "Nothing playing"
                                    color: "#e1e8eb"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 15
                                    font.bold: true
                                    width: parent.width
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: root.mediaPlayer ? (root.mediaPlayer.trackArtist || root.mediaPlayer.identity || "Unknown artist") : "NO MPRIS PLAYER"
                                    color: "#9ba9b3"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 11
                                    width: parent.width
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: root.mediaPlayer && root.mediaPlayer.trackAlbum ? root.mediaPlayer.trackAlbum : ""
                                    color: "#78848a"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 10
                                    width: parent.width
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: "#30383d" }

                        Item {
                            width: parent.width
                            height: 35

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                height: 7
                                radius: 2
                                color: "#30383d"
                                Rectangle {
                                    width: parent.width * Math.max(0, Math.min(1,
                                        root.mediaPlayer && root.mediaPlayer.lengthSupported && root.mediaPlayer.length > 0
                                            ? root.mediaPlayer.position / root.mediaPlayer.length : 0))
                                    height: parent.height
                                    radius: 2
                                    color: "#9ebccc"
                                }
                            }
                            Text {
                                anchors.left: parent.left
                                anchors.bottom: parent.bottom
                                text: root.mediaPlayer ? root.formatDuration(root.mediaPlayer.position) : "--:--"
                                color: "#9ba9b3"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 10
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                text: root.mediaPlayer && root.mediaPlayer.lengthSupported
                                    ? root.formatDuration(root.mediaPlayer.length) : "--:--"
                                color: "#9ba9b3"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 10
                            }
                        }

                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 14

                            Rectangle {
                                width: 58
                                height: 42
                                radius: 4
                                color: previousArea.containsMouse ? "#293137" : "transparent"
                                border.color: "#687278"
                                opacity: root.mediaPlayer && root.mediaPlayer.canGoPrevious ? 1 : 0.35
                                Text { anchors.centerIn: parent; text: ""; color: "#d6e5f0"; font.pixelSize: 15 }
                                MouseArea {
                                    id: previousArea
                                    anchors.fill: parent
                                    enabled: root.mediaPlayer && root.mediaPlayer.canGoPrevious
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.mediaPlayer.previous()
                                }
                            }

                            Rectangle {
                                width: 70
                                height: 42
                                radius: 4
                                color: playArea.containsMouse ? "#dce6eb" : "#cad5df"
                                opacity: root.mediaPlayer && root.mediaPlayer.canTogglePlaying ? 1 : 0.35
                                Text {
                                    anchors.centerIn: parent
                                    text: root.mediaPlayer && root.mediaPlayer.isPlaying ? "" : ""
                                    color: "#101416"
                                    font.pixelSize: 16
                                }
                                MouseArea {
                                    id: playArea
                                    anchors.fill: parent
                                    enabled: root.mediaPlayer && root.mediaPlayer.canTogglePlaying
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.mediaPlayer.togglePlaying()
                                }
                            }

                            Rectangle {
                                width: 58
                                height: 42
                                radius: 4
                                color: nextArea.containsMouse ? "#293137" : "transparent"
                                border.color: "#687278"
                                opacity: root.mediaPlayer && root.mediaPlayer.canGoNext ? 1 : 0.35
                                Text { anchors.centerIn: parent; text: ""; color: "#d6e5f0"; font.pixelSize: 15 }
                                MouseArea {
                                    id: nextArea
                                    anchors.fill: parent
                                    enabled: root.mediaPlayer && root.mediaPlayer.canGoNext
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.mediaPlayer.next()
                                }
                            }
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: root.mediaPlayer ? root.mediaPlayer.identity.toUpperCase() : "WAITING FOR A PLAYER"
                            color: "#78848a"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 9
                            font.letterSpacing: 1.2
                        }
                    }
                }
            }

            PopupWindow {
                id: aiPopup
                anchor.item: aiButton
                anchor.edges: Edges.Bottom | Edges.Right
                anchor.gravity: Edges.Bottom | Edges.Left
                anchor.margins.top: 6
                visible: false
                grabFocus: true
                implicitWidth: 390
                implicitHeight: 408

                Rectangle {
                    anchors.fill: parent
                    color: "#101416"
                    border.color: "#747c80"
                    border.width: 2
                    radius: 4

                    Column {
                        anchors.fill: parent
                        anchors.margins: 22
                        spacing: 13

                        Row {
                            width: parent.width
                            spacing: 14

                            Rectangle {
                                width: 38
                                height: 38
                                radius: 4
                                color: "#cad5df"
                                Text {
                                    anchors.centerIn: parent
                                    text: "󰚩"
                                    color: "#101416"
                                    font.pixelSize: 19
                                }
                            }

                            Column {
                                width: parent.width - 110
                                spacing: 3
                                Text {
                                    text: "AI Usage"
                                    color: "#e1e8eb"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 17
                                    font.bold: true
                                }
                                Text {
                                    text: "LOCAL SESSION METRICS"
                                    color: "#9ba9b3"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 10
                                    font.letterSpacing: 1.3
                                }
                            }

                            Rectangle {
                                width: 58
                                height: 28
                                anchors.verticalCenter: parent.verticalCenter
                                color: refreshArea.containsMouse ? "#293137" : "transparent"
                                border.color: "#687278"
                                radius: 3
                                Text {
                                    anchors.centerIn: parent
                                    text: "REFRESH"
                                    color: "#c7d4df"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 9
                                }
                                MouseArea {
                                    id: refreshArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: codingRefreshProcess.running = true
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: "#30383d" }

                        Item {
                            width: parent.width
                            height: 93

                            Text {
                                id: claudeTitle
                                anchors.left: parent.left
                                anchors.top: parent.top
                                text: "CLAUDE CODE"
                                color: "#d8b99c"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 12
                                font.bold: true
                                font.letterSpacing: 1.1
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.verticalCenter: claudeTitle.verticalCenter
                                text: root.aiUsage.claude.active ? "ACTIVE" : "IDLE"
                                color: root.aiUsage.claude.active ? "#a9c7b0" : "#78848a"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 10
                            }
                            Text {
                                anchors.left: parent.left
                                anchors.top: claudeTitle.bottom
                                anchors.topMargin: 8
                                text: "Today  " + root.formatTokens(root.aiUsage.claude.tokens_today) + " tokens"
                                color: "#c7d4df"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 12
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.top: claudeTitle.bottom
                                anchors.topMargin: 8
                                text: root.aiUsage.claude.primary
                                    ? root.resetLabel(root.aiUsage.claude.primary.resets_at)
                                    : "quota unavailable"
                                color: "#9ba9b3"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 11
                            }
                            Text {
                                id: claudeBarLabel
                                anchors.left: parent.left
                                anchors.bottom: claudeBar.top
                                anchors.bottomMargin: 4
                                text: root.aiUsage.claude.primary
                                    ? root.windowName(root.aiUsage.claude.primary.window_minutes) + " LIMIT"
                                    : "USAGE LIMIT"
                                color: "#78848a"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 9
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.verticalCenter: claudeBarLabel.verticalCenter
                                text: root.aiUsage.claude.primary
                                    ? Math.round(root.aiUsage.claude.primary.used_percent) + "%"
                                    : "--"
                                color: "#9ba9b3"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 9
                            }
                            Rectangle {
                                id: claudeBar
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 7
                                radius: 2
                                color: "#30383d"
                                Rectangle {
                                    width: parent.width * Math.max(0, Math.min(1,
                                        root.aiUsage.claude.primary
                                            ? root.aiUsage.claude.primary.used_percent / 100 : 0))
                                    height: parent.height
                                    radius: 2
                                    color: "#d8b99c"
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: "#30383d" }

                        Item {
                            width: parent.width
                            height: 177

                            Text {
                                id: codexTitle
                                anchors.left: parent.left
                                anchors.top: parent.top
                                text: "CODEX"
                                color: "#9ebccc"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 12
                                font.bold: true
                                font.letterSpacing: 1.1
                            }
                            Rectangle {
                                anchors.left: codexTitle.right
                                anchors.leftMargin: 10
                                anchors.verticalCenter: codexTitle.verticalCenter
                                width: codexPlan.implicitWidth + 12
                                height: 20
                                color: "transparent"
                                border.color: "#687278"
                                radius: 3
                                Text {
                                    id: codexPlan
                                    anchors.centerIn: parent
                                    text: (root.aiUsage.codex.plan || "unknown").toUpperCase()
                                    color: "#aab8c2"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 9
                                }
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.verticalCenter: codexTitle.verticalCenter
                                text: root.aiUsage.codex.active ? "ACTIVE" : "IDLE"
                                color: root.aiUsage.codex.active ? "#a9c7b0" : "#78848a"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 10
                            }
                            Text {
                                id: codexToday
                                anchors.left: parent.left
                                anchors.top: codexTitle.bottom
                                anchors.topMargin: 10
                                text: "Today  " + root.formatTokens(root.aiUsage.codex.tokens_today) + " tokens"
                                color: "#c7d4df"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 12
                            }

                            Item {
                                id: primaryUsage
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: codexToday.bottom
                                anchors.topMargin: 14
                                height: 49

                                Text {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    text: root.aiUsage.codex.primary
                                        ? root.windowName(root.aiUsage.codex.primary.window_minutes) : "PRIMARY WINDOW"
                                    color: "#9ba9b3"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 10
                                }
                                Text {
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    text: root.aiUsage.codex.primary
                                        ? Math.round(root.aiUsage.codex.primary.used_percent) + "% used" : "unavailable"
                                    color: "#d6e5f0"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 10
                                }
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.topMargin: 19
                                    height: 7
                                    radius: 2
                                    color: "#30383d"
                                    Rectangle {
                                        width: parent.width * Math.max(0, Math.min(1,
                                            root.aiUsage.codex.primary ? root.aiUsage.codex.primary.used_percent / 100 : 0))
                                        height: parent.height
                                        radius: 2
                                        color: "#9ebccc"
                                    }
                                }
                                Text {
                                    anchors.left: parent.left
                                    anchors.bottom: parent.bottom
                                    text: root.aiUsage.codex.primary
                                        ? root.resetLabel(root.aiUsage.codex.primary.resets_at) : "No local quota data"
                                    color: "#78848a"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 9
                                }
                            }

                            Item {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: primaryUsage.bottom
                                anchors.topMargin: 8
                                height: 42

                                Text {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    text: root.aiUsage.codex.secondary
                                        ? root.windowName(root.aiUsage.codex.secondary.window_minutes) : "SECONDARY WINDOW"
                                    color: "#9ba9b3"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 10
                                }
                                Text {
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    text: root.aiUsage.codex.secondary
                                        ? Math.round(root.aiUsage.codex.secondary.used_percent) + "% used" : "unavailable"
                                    color: "#d6e5f0"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 10
                                }
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: 7
                                    radius: 2
                                    color: "#30383d"
                                    Rectangle {
                                        width: parent.width * Math.max(0, Math.min(1,
                                            root.aiUsage.codex.secondary ? root.aiUsage.codex.secondary.used_percent / 100 : 0))
                                        height: parent.height
                                        radius: 2
                                        color: "#708c9b"
                                    }
                                }
                            }
                        }
                    }
                }
            }

            PopupWindow {
                id: mixer
                anchor.item: volumeButton
                anchor.edges: Edges.Bottom | Edges.Right
                anchor.gravity: Edges.Bottom | Edges.Left
                anchor.margins.top: 6
                visible: false
                grabFocus: true
                implicitWidth: 380
                implicitHeight: 442

                Rectangle {
                    anchors.fill: parent
                    color: "#101416"
                    border.color: "#747c80"
                    border.width: 2
                    radius: 4

                    Column {
                        anchors.fill: parent
                        anchors.margins: 22
                        spacing: 13

                        Row {
                            spacing: 14

                            Rectangle {
                                width: 38
                                height: 38
                                radius: 4
                                color: "#cad5df"
                                Text {
                                    anchors.centerIn: parent
                                    text: ""
                                    color: "#101416"
                                    font.pixelSize: 19
                                }
                            }

                            Column {
                                spacing: 3
                                Text {
                                    text: "Audio Output"
                                    color: "#e1e8eb"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 17
                                    font.bold: true
                                }
                                Text {
                                    text: "PIPEWIRE MIXER"
                                    color: "#9ba9b3"
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 11
                                    font.letterSpacing: 1.5
                                }
                            }
                        }

                        Item {
                            id: sourceRow
                            width: parent.width
                            height: 104
                            property var sink: Pipewire.defaultAudioSink

                            PwObjectTracker {
                                objects: [sourceRow.sink]
                            }

                            Text {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                text: "OUTPUT DEVICES"
                                color: "#9ba9b3"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 10
                                font.bold: true
                                font.letterSpacing: 1.2
                            }

                            ScrollView {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.topMargin: 18
                                anchors.bottom: parent.bottom
                                clip: true

                                Column {
                                    width: parent.width

                                    Repeater {
                                        model: Pipewire.nodes.values.filter(node => !node.isStream && node.isSink && node.audio)

                                        Rectangle {
                                            id: outputRow
                                            required property var modelData
                                            width: parent.width
                                            height: 28
                                            radius: 3
                                            color: outputArea.containsMouse ? "#263035"
                                                : modelData === Pipewire.defaultAudioSink ? "#1d262a" : "transparent"

                                            PwObjectTracker {
                                                objects: [outputRow.modelData]
                                            }

                                            Text {
                                                anchors.left: parent.left
                                                anchors.leftMargin: 8
                                                anchors.right: activeOutput.left
                                                anchors.rightMargin: 8
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: parent.modelData.description || parent.modelData.nickname || parent.modelData.name
                                                color: parent.modelData === Pipewire.defaultAudioSink ? "#e1e8eb" : "#c7d4df"
                                                font.family: "JetBrainsMono Nerd Font"
                                                font.pixelSize: 12
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                id: activeOutput
                                                anchors.right: parent.right
                                                anchors.rightMargin: 8
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: parent.modelData === Pipewire.defaultAudioSink ? "ACTIVE" : ""
                                                color: "#9eb5c4"
                                                font.family: "JetBrainsMono Nerd Font"
                                                font.pixelSize: 9
                                                font.bold: true
                                            }
                                            MouseArea {
                                                id: outputArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: Pipewire.preferredDefaultAudioSink = outputRow.modelData
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: "#30383d" }

                        Item {
                            id: masterRow
                            width: parent.width
                            height: 54
                            property var sink: Pipewire.defaultAudioSink

                            PwObjectTracker {
                                objects: [masterRow.sink]
                            }

                            Text {
                                id: masterLabel
                                anchors.left: parent.left
                                anchors.top: parent.top
                                text: parent.sink && parent.sink.description ? parent.sink.description : "Master volume"
                                color: "#c7d4df"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 13
                                elide: Text.ElideRight
                                width: parent.width - masterPercent.width - 8
                            }
                            Text {
                                id: masterPercent
                                anchors.right: parent.right
                                anchors.verticalCenter: masterLabel.verticalCenter
                                text: parent.sink && parent.sink.audio ? Math.round(parent.sink.audio.volume * 100) + "%" : "--"
                                color: "#d6e5f0"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 13
                            }
                            Slider {
                                id: masterSlider
                                anchors.left: parent.left
                                anchors.leftMargin: 40
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 24
                                from: 0
                                to: 1.5
                                value: parent.sink && parent.sink.audio ? parent.sink.audio.volume : 0
                                enabled: parent.sink && parent.sink.audio
                                onMoved: parent.sink.audio.volume = value
                                background: Rectangle {
                                    id: masterTrack
                                    x: parent.leftPadding
                                    y: parent.topPadding + parent.availableHeight / 2 - height / 2
                                    width: parent.availableWidth
                                    height: 5
                                    radius: 2
                                    color: "#30383d"
                                    Rectangle {
                                        width: masterTrack.parent.visualPosition * parent.width
                                        height: parent.height
                                        radius: 2
                                        color: "#cad5df"
                                    }
                                }
                                handle: Rectangle {
                                    x: parent.leftPadding + parent.visualPosition * (parent.availableWidth - width)
                                    y: parent.topPadding + parent.availableHeight / 2 - height / 2
                                    width: 12
                                    height: 12
                                    radius: 6
                                    color: "#e1e8eb"
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    preventStealing: true
                                    cursorShape: Qt.PointingHandCursor

                                    function setVolume(pointerX) {
                                        if (masterRow.sink && masterRow.sink.audio)
                                            masterRow.sink.audio.volume = Math.max(0, Math.min(1.5, pointerX / width * 1.5))
                                    }

                                    onPressed: mouse => setVolume(mouse.x)
                                    onPositionChanged: mouse => {
                                        if (pressed)
                                            setVolume(mouse.x)
                                    }
                                }
                            }
                            MouseArea {
                                anchors.left: parent.left
                                anchors.bottom: parent.bottom
                                width: 30
                                height: 24
                                Rectangle {
                                    anchors.fill: parent
                                    radius: 3
                                    color: "transparent"
                                    border.color: "#687278"
                                    Text {
                                        anchors.centerIn: parent
                                        text: parent.parent.parent.sink && parent.parent.parent.sink.audio && parent.parent.parent.sink.audio.muted ? "MUT" : "ON"
                                        color: "#c7d4df"
                                        font.family: "JetBrainsMono Nerd Font"
                                        font.pixelSize: 10
                                    }
                                }
                                onClicked: {
                                    if (parent.sink && parent.sink.audio)
                                        parent.sink.audio.muted = !parent.sink.audio.muted
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: "#30383d" }

                        Text {
                            text: "Applications"
                            color: "#aab8c2"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 11
                            font.bold: true
                            font.letterSpacing: 1.2
                        }

                        ScrollView {
                            width: parent.width
                            height: 135
                            clip: true

                            Column {
                                width: parent.width
                                spacing: 12

                                Repeater {
                                    model: Pipewire.nodes.values.filter(node => {
                                        if (!node.isStream || node.isSink || !node.audio)
                                            return false
                                        const name = node.name || ""
                                        const mediaName = (node.properties && node.properties["media.name"]) || ""
                                        return name !== "quickshell" && mediaName !== "quickshell"
                                    })

                                    Item {
                                        id: appRow
                                        required property var modelData
                                        width: parent.width
                                        height: 72

                                        PwObjectTracker {
                                            objects: [appRow.modelData]
                                        }
                                        property real level: 0

                                        PwNodePeakMonitor {
                                            id: appPeak
                                            node: appRow.modelData
                                            enabled: mixer.visible
                                        }
                                        Timer {
                                            interval: 50
                                            running: mixer.visible
                                            repeat: true
                                            onTriggered: {
                                                const peak = Math.max(0, Math.min(1, appPeak.peak || 0))
                                                if (peak > appRow.level)
                                                    appRow.level += (peak - appRow.level) * 0.7
                                                else
                                                    appRow.level += (peak - appRow.level) * 0.2
                                                if (appRow.level < 0.005)
                                                    appRow.level = 0
                                            }
                                        }

                                        Text {
                                            id: appLabel
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            width: parent.width - appPercent.width - 8
                                            text: (parent.modelData.properties && parent.modelData.properties["application.name"])
                                                || parent.modelData.description || parent.modelData.name
                                            color: "#c7d4df"
                                            font.family: "JetBrainsMono Nerd Font"
                                            font.pixelSize: 13
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            id: appPercent
                                            anchors.right: parent.right
                                            anchors.verticalCenter: appLabel.verticalCenter
                                            text: parent.modelData.audio ? Math.round(parent.modelData.audio.volume * 100) + "%" : "--"
                                            color: "#d6e5f0"
                                            font.family: "JetBrainsMono Nerd Font"
                                            font.pixelSize: 13
                                        }
                                        Rectangle {
                                            id: appLevelTrack
                                            anchors.left: parent.left
                                            anchors.leftMargin: 40
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.topMargin: 25
                                            height: 3
                                            radius: 2
                                            color: "#30383d"
                                            Rectangle {
                                                width: parent.width * appRow.level
                                                height: parent.height
                                                radius: 2
                                                color: "#708c9b"
                                            }
                                        }
                                        Slider {
                                            id: appSlider
                                            anchors.left: parent.left
                                            anchors.leftMargin: 40
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            height: 24
                                            from: 0
                                            to: 1.5
                                            value: parent.modelData.audio ? parent.modelData.audio.volume : 0
                                            enabled: parent.modelData.audio
                                            onMoved: parent.modelData.audio.volume = value
                                            background: Rectangle {
                                                id: appTrack
                                                x: parent.leftPadding
                                                y: parent.topPadding + parent.availableHeight / 2 - height / 2
                                                width: parent.availableWidth
                                                height: 5
                                                radius: 2
                                                color: "#30383d"
                                                Rectangle {
                                                    width: appTrack.parent.visualPosition * parent.width
                                                    height: parent.height
                                                    radius: 2
                                                    color: "#9eb5c4"
                                                }
                                            }
                                            handle: Rectangle {
                                                x: parent.leftPadding + parent.visualPosition * (parent.availableWidth - width)
                                                y: parent.topPadding + parent.availableHeight / 2 - height / 2
                                                width: 11
                                                height: 11
                                                radius: 6
                                                color: "#d6e5f0"
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                preventStealing: true
                                                cursorShape: Qt.PointingHandCursor

                                                function setVolume(pointerX) {
                                                    if (appRow.modelData.audio)
                                                        appRow.modelData.audio.volume = Math.max(0, Math.min(1.5, pointerX / width * 1.5))
                                                }

                                                onPressed: mouse => setVolume(mouse.x)
                                                onPositionChanged: mouse => {
                                                    if (pressed)
                                                        setVolume(mouse.x)
                                                }
                                            }
                                        }
                                        MouseArea {
                                            anchors.left: parent.left
                                            anchors.bottom: parent.bottom
                                            width: 30
                                            height: 24
                                            Rectangle {
                                                anchors.fill: parent
                                                radius: 3
                                                color: "transparent"
                                                border.color: "#687278"
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: parent.parent.parent.modelData.audio && parent.parent.parent.modelData.audio.muted ? "MUT" : "ON"
                                                    color: "#c7d4df"
                                                    font.family: "JetBrainsMono Nerd Font"
                                                    font.pixelSize: 10
                                                }
                                            }
                                            onClicked: {
                                                if (parent.modelData.audio)
                                                    parent.modelData.audio.muted = !parent.modelData.audio.muted
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

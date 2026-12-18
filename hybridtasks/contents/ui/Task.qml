/*
    SPDX-FileCopyrightText: 2026 Colby Johanson

    SPDX-License-Identifier: GPL-2.0-or-later
*/

import QtQuick
import QtQuick.Layouts
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC3
import org.kde.ksvg as KSvg
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager

import "../code/labels.js" as Labels

// One slot on the bar: a launcher, a single window, or a grouped app.
// It can also carry a "stub" after it: the collapsed minimized windows of the
// app's cluster (only on the cluster's last slot).
Item {
    id: task

    required property var model
    required property int index

    property var tasksModel
    property var labels: ({})
    property int rowHeight
    property int iconSize
    property int minLabelWidth
    property int maxLabelWidth
    property bool vertical
    property bool hoverList: false      // hovering a group shows its window list instead of a tooltip
    property bool audioIndicator: true  // show the playing/muted indicator
    property int groupIndicator: 1      // GroupIndicator.mode
    property int panelLocation: PlasmaCore.Types.BottomEdge

    // Set by main.qml's layout pass.
    property int labelCap: 100000       // shared max width for labelled buttons
    property bool ownHidden: false      // this window is collapsed into a stub
    property bool overflowHidden: false // moved into the "+N" list
    property var stubRows: []           // minimized windows collapsed after this slot

    // Extras from main.qml.
    property var audio: null            // { playing, muted } or null
    property var badge: null            // { count, progress } or null
    property var notification: null     // { count, titles } of unseen notifications, or null
    readonly property int notificationCount: notification ? notification.count : 0
    readonly property bool showAudio: audioIndicator && !!audio && (audio.playing || audio.muted)
    readonly property int badgeCount: badge ? badge.count : 0
    readonly property real progress: badge ? badge.progress : -1

    signal activateRequested(int row)
    signal groupMenuRequested(int row, Item item)
    signal groupClicked(int row, Item item)
    signal hoverListRequested(int row, Item item)
    signal stubHoverRequested(var rows, Item item)
    signal hoverEnded()
    signal stubRequested(var rows, Item item)
    signal stubMenuRequested(var rows, Item item)
    signal contextMenuRequested(int row, Item item)
    // ids empty = stop highlighting. owner: the hovered part (button or stub).
    signal highlightRequested(var ids, Item owner)
    signal newInstanceRequested(int row)
    signal dragMoved(Item item, real x, real y, real pressX)
    signal dragFinished()
    signal muteToggled()

    property bool dragging: false

    readonly property bool isLauncher: !!model.IsLauncher
    readonly property bool isGroup: !!model.IsGroupParent
    readonly property var winIds: model.WinIdList || []
    readonly property string shortLabel: !isGroup && winIds.length ? (labels[String(winIds[0])] || "") : ""
    readonly property bool showLabel: shortLabel !== "" && !vertical
    // A function, not a property: a stored QModelIndex dangles after the proxy
    // model regroups/re-sorts, and using it can segfault plasmashell.
    function modelIndex() { return tasksModel.makeModelIndex(index); }

    // Widths main.qml uses to plan the layout. They don't depend on the layout
    // state, so planning can't feed back into itself.
    readonly property int hPad: Math.max(Kirigami.Units.smallSpacing * 2,
                                         frame.margins.left, frame.margins.right) + 1
    readonly property int iconOnlyWidth: rowHeight + Kirigami.Units.smallSpacing
    readonly property int naturalWidth: showLabel
        ? Math.max(minLabelWidth, Math.min(maxLabelWidth,
                   hPad + iconSize + content.spacing + Math.ceil(labelMetrics.advanceWidth)
                   + (showAudio ? content.spacing + audioSize : 0) + hPad))
        : iconOnlyWidth
    readonly property int compactWidth: showLabel ? Math.min(naturalWidth, minLabelWidth) : iconOnlyWidth
    readonly property int stubWidth: iconOnlyWidth
    readonly property int audioSize: Math.max(12, Math.round(iconSize * 0.6))

    // Set by main.qml so each row of a multi-row bar reaches the right edge:
    // extraWidth widens this button, trailingGap is blank space after it.
    property int extraWidth: 0
    property int trailingGap: 0
    readonly property int ownWidth: ownHidden ? 0 : Math.max(compactWidth, Math.min(naturalWidth, labelCap)) + extraWidth
    width: overflowHidden ? 0 : ownWidth + (stubRows.length ? stubWidth : 0) + trailingGap
    height: rowHeight
    visible: width > 0

    // ---- the window's own button ---------------------------------------------
    Item {
        id: own
        width: task.ownWidth
        height: parent.height
        visible: !task.ownHidden
        opacity: task.dragging ? 0.5 : 1

        readonly property bool hovered: mouse.containsMouse

        // Breeze task-button background (same SVG the stock task manager uses).
        KSvg.FrameSvgItem {
            id: frame
            anchors.fill: parent
            anchors.margins: 1
            imagePath: "widgets/tasks"
            visible: !task.isLauncher || own.hovered
            prefix: task.model.IsDemandingAttention ? ["attention", "normal"]
                  : task.model.IsActive ? (own.hovered ? ["hover", "focus"] : ["focus"])
                  : own.hovered ? ["hover", "normal"]
                  : task.model.IsMinimized ? ["minimized", "normal"]
                  : ["normal"]
        }

        // Measure the full label text. (A Label's implicitWidth shrinks once
        // it has been elided, so it can't be used to size the button.)
        TextMetrics {
            id: labelMetrics
            font: label.font
            text: task.shortLabel
        }

        RowLayout {
            id: content
            anchors.fill: parent
            // Icon-only buttons can be narrower than icon + padding; shrink the
            // padding evenly so the icon stays centred (and so does the group arrow).
            anchors.leftMargin: task.showLabel ? task.hPad : Math.min(task.hPad, Math.floor((own.width - task.iconSize) / 2))
            anchors.rightMargin: task.showLabel ? task.hPad : Math.min(task.hPad, Math.ceil((own.width - task.iconSize) / 2))
            spacing: Kirigami.Units.smallSpacing

            Kirigami.Icon {
                source: task.model.decoration
                Layout.preferredWidth: task.iconSize
                Layout.preferredHeight: task.iconSize
                Layout.alignment: task.showLabel ? (Qt.AlignLeft | Qt.AlignVCenter) : Qt.AlignCenter
                opacity: task.model.IsMinimized ? 0.6 : 1
            }
            PC3.Label {
                id: label
                visible: task.showLabel
                text: task.shortLabel
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                // Paths are most recognisable by their end ("…/robot/firmware");
                // other titles by their start.
                elide: /^\S*\/\S*$/.test(task.shortLabel) ? Text.ElideLeft : Text.ElideRight
                maximumLineCount: 1
                opacity: task.model.IsMinimized ? 0.7 : 1
            }
            AudioIcon {
                visible: task.showLabel && task.showAudio
                muted: !!task.audio && task.audio.muted
                Layout.preferredWidth: task.audioSize
                Layout.preferredHeight: task.audioSize
                Layout.alignment: Qt.AlignVCenter
                onToggled: task.muteToggled()
            }
        }

        // Icon-only buttons: audio indicator in the top-left corner.
        AudioIcon {
            visible: !task.showLabel && task.showAudio
            muted: !!task.audio && task.audio.muted
            width: task.audioSize * 0.8
            height: width
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.margins: 2
            z: 2
            onToggled: task.muteToggled()
        }

        // Unread count (Unity launcher API: Slack, Thunderbird, ...).
        Rectangle {
            visible: task.badgeCount > 0
            z: 2
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 1
            height: Math.max(12, Math.round(task.rowHeight * 0.42))
            width: Math.max(height, badgeText.implicitWidth + height * 0.5)
            radius: height / 2
            color: Kirigami.Theme.highlightColor
            PC3.Label {
                id: badgeText
                anchors.centerIn: parent
                text: task.badgeCount > 99 ? "99+" : task.badgeCount
                color: Kirigami.Theme.highlightedTextColor
                font.pixelSize: parent.height * 0.72
                font.bold: true
            }
        }

        // Unseen desktop notifications: bell (+ count). Apps that send their own
        // unread count already show it above, so they don't get a bell too.
        NotificationBell {
            visible: task.notificationCount > 0 && task.badgeCount === 0
            count: task.notificationCount
            size: Math.max(12, Math.round(task.rowHeight * 0.42))
            z: 2
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 1
        }

        // Progress (downloads, copies, builds...).
        Rectangle {
            visible: task.progress >= 0
            z: 2
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.leftMargin: task.hPad
            anchors.bottomMargin: 2
            height: 3
            radius: 1.5
            width: Math.max(0, (parent.width - task.hPad * 2) * Math.min(1, task.progress))
            color: Kirigami.Theme.highlightColor
        }

        // Dropping files: hold over a button to bring its window forward,
        // drop to open the files with that app.
        DropArea {
            anchors.fill: parent
            onEntered: (drag) => { if (drag.hasUrls) dragRaiseTimer.restart(); }
            onExited: dragRaiseTimer.stop()
            onDropped: (drop) => {
                dragRaiseTimer.stop();
                if (!drop.hasUrls) return;
                task.tasksModel.requestOpenUrls(task.modelIndex(), drop.urls);
                drop.accept();
            }
            Timer {
                id: dragRaiseTimer
                interval: 600
                onTriggered: {
                    if (task.isGroup) task.groupMenuRequested(task.index, own);
                    else if (!task.isLauncher) task.tasksModel.requestActivate(task.modelIndex());
                }
            }
        }

        // Grouped apps: window count or arrow.
        GroupIndicator {
            mode: task.groupIndicator
            count: task.isGroup ? (task.model.ChildCount || 0) : 0
            location: task.panelLocation
            rowHeight: task.rowHeight
            iconSize: task.iconSize
        }

        PlasmaCore.ToolTipArea {
            anchors.fill: parent
            // A group's hover list replaces its tooltip.
            active: !task.dragging && !(task.isGroup && task.hoverList)
            mainText: task.isLauncher ? (task.model.AppName || task.model.display)
                    : task.isGroup ? task.model.AppName
                    : Labels.cleanTitle(task.model.display, task.model.AppName)
            subText: (task.isLauncher ? "Not running"
                      : task.isGroup ? task.model.ChildCount + " windows"
                      : task.model.AppName)
                     + (task.notificationCount
                        ? "\n\n" + (task.notificationCount === 1 ? "1 new notification" : task.notificationCount + " new notifications")
                          + task.notification.titles.map(t => "\n• " + t).join("")
                        : "")
            location: PlasmaCore.Types.Floating
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            cursorShape: task.dragging ? Qt.ClosedHandCursor : Qt.ArrowCursor

            property point pressPos
            onPressed: (m) => { pressPos = Qt.point(m.x, m.y); }
            onPositionChanged: (m) => {
                if (!(m.buttons & Qt.LeftButton)) return;
                if (!task.dragging && Math.hypot(m.x - pressPos.x, m.y - pressPos.y) < Qt.styleHints.startDragDistance) return;
                if (!task.dragging) { task.dragging = true; highlightTimer.stop(); task.highlightRequested([], own); task.hoverEnded(); }
                task.dragMoved(task, m.x, m.y, pressPos.x);
            }
            onReleased: {
                if (task.dragging) { task.dragging = false; task.dragFinished(); }
            }
            onCanceled: {
                if (task.dragging) { task.dragging = false; task.dragFinished(); }
            }

            onContainsMouseChanged: {
                if (containsMouse && !task.isLauncher && !task.dragging) highlightTimer.start();
                else { highlightTimer.stop(); task.highlightRequested([], own); task.hoverEnded(); }
            }

            onClicked: (m) => {
                if (task.dragging) return;
                highlightTimer.stop();
                if (m.button === Qt.MiddleButton) {
                    task.highlightRequested([], own);
                    task.newInstanceRequested(task.index);
                } else if (m.button === Qt.RightButton) {
                    task.highlightRequested([], own);
                    task.contextMenuRequested(task.index, own);
                } else if (task.isGroup) {
                    task.groupClicked(task.index, own);
                } else {
                    // main.qml decides between activate and minimize, and
                    // whether to flash the window.
                    task.activateRequested(task.index);
                }
            }
        }

        // Short delay so sweeping the mouse along the bar doesn't flash windows.
        Timer {
            id: highlightTimer
            interval: 250
            onTriggered: {
                var ids = task.winIds;
                if (task.isGroup) {
                    ids = [];
                    var n = task.tasksModel.rowCount(task.modelIndex());
                    for (var c = 0; c < n; c++) {
                        var cids = task.tasksModel.data(task.tasksModel.makeModelIndex(task.index, c),
                                                        TaskManager.AbstractTasksModel.WinIdList) || [];
                        ids = ids.concat(cids);
                    }
                }
                task.highlightRequested(ids, own);
                if (task.isGroup) task.hoverListRequested(task.index, own);
            }
        }
    }

    // ---- collapsed minimized windows ---------------------------------------------
    Item {
        id: stub
        x: task.ownWidth
        width: task.stubWidth
        height: parent.height
        visible: task.stubRows.length > 0

        KSvg.FrameSvgItem {
            anchors.fill: parent
            anchors.margins: 1
            imagePath: "widgets/tasks"
            prefix: stubMouse.containsMouse ? ["hover", "normal"] : ["minimized", "normal"]
        }
        Kirigami.Icon {
            anchors.centerIn: parent
            width: task.iconSize
            height: task.iconSize
            source: task.model.decoration
            opacity: 0.5
        }
        NotificationBell {
            visible: task.notificationCount > 0 && task.badgeCount === 0
            count: task.notificationCount
            size: Math.max(12, Math.round(task.rowHeight * 0.42))
            z: 2
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 1
        }
        GroupIndicator {
            mode: task.groupIndicator
            count: task.stubRows.length
            location: task.panelLocation
            rowHeight: task.rowHeight
            iconSize: task.iconSize
        }
        // The minimized windows' ids and titles, for hover.
        function stubData(role) {
            return task.stubRows.map(r => task.tasksModel.data(task.tasksModel.makeModelIndex(r), role));
        }
        PlasmaCore.ToolTipArea {
            anchors.fill: parent
            active: !(task.hoverList && task.stubRows.length > 1)
            mainText: (task.stubRows.length === 1 ? "1 minimized " : task.stubRows.length + " minimized ")
                      + (task.model.AppName || "") + (task.stubRows.length === 1 ? " window" : " windows")
            subText: stubMouse.containsMouse
                     ? stub.stubData(Qt.DisplayRole).map(t => "• " + Labels.cleanTitle(t, task.model.AppName)).join("\n")
                     : ""
            location: PlasmaCore.Types.Floating
        }
        MouseArea {
            id: stubMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onContainsMouseChanged: {
                if (containsMouse) stubHighlightTimer.start();
                else { stubHighlightTimer.stop(); task.highlightRequested([], stub); task.hoverEnded(); }
            }
            onClicked: (m) => {
                stubHighlightTimer.stop();
                task.highlightRequested([], stub);
                if (m.button === Qt.RightButton) task.stubMenuRequested(task.stubRows, stub);
                else task.stubRequested(task.stubRows, stub);
            }
        }
        // Like the other buttons: after a short pause, show where the windows
        // are (KWin's highlight effect also shows minimized windows).
        Timer {
            id: stubHighlightTimer
            interval: 250
            onTriggered: {
                task.highlightRequested([].concat(...stub.stubData(TaskManager.AbstractTasksModel.WinIdList).map(l => l || [])), stub);
                if (task.stubRows.length > 1) task.stubHoverRequested(task.stubRows, stub);
            }
        }
    }
}

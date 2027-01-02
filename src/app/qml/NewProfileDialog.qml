pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import GameScrcpy.Theme
import GameScrcpy.Icons
import GameScrcpy.Controls
import GameScrcpy.App

Dialog {
    id: dialog

    property string serial
    property bool importable: false
    property var templates: []
    property int chosen: 0
    property string source: "template"
    property bool nameEdited: false
    property bool applyAfter: true
    property string failure
    readonly property var mirrors: DeviceManager.mirrors
    readonly property var games: {
        const apps = []
        for (const mirror of mirrors) {
            if (mirror.app !== "" && !apps.includes(mirror.app))
                apps.push(mirror.app)
        }
        return apps
    }
    readonly property var gameChoices: [""].concat(games)
    readonly property string game: gameChoices[gameSelect.currentIndex] ?? ""
    readonly property var target: {
        if (serial !== "")
            return mirrors.find(mirror => mirror.serial === serial) ?? null
        const free = mirrors.filter(mirror => (mirror.editingId ?? "") === "" && (mirror.previewId ?? "") === "")
        return free.find(mirror => game !== "" && mirror.app === game) ?? free[0] ?? null
    }
    readonly property var current: templates[chosen] ?? null
    readonly property bool blankChosen: current !== null && current.controls === 0
    readonly property bool portrait: orientation.currentIndex === 1
    readonly property real sideGap: Theme.space.lg + Theme.space.xxs
    readonly property real navWidth: Theme.size.newProfileNav
    readonly property real sideWidth: Theme.size.newProfileSide
    readonly property real room: parent ? parent.width - 2 * Theme.space.xxl : 0
    readonly property bool narrow: room > 0 && room < Theme.size.newProfileDialog
    readonly property real middleWidth: dialog.narrow ? body.width
                                                      : body.width - navWidth - sideWidth - 2 * sideGap
    readonly property real tileWidth: (dialog.middleWidth - 2 * Theme.space.sm) / 3
    readonly property string runningOn: mirrors.filter(mirror => game !== "" && mirror.app === game)
                                               .map(mirror => mirror.name).join(qsTr(", ", "list separator"))
    readonly property string problem: dialog.failure

    signal created(string id, bool editing)
    signal usedOn(string id, string serial, string name, string previous)
    signal importRequested()

    function start(app: string) {
        dialog.templates = ProfileLibrary.templates()
        dialog.failure = ""
        dialog.source = "template"
        dialog.chosen = Math.max(0, dialog.templates.findIndex(each => each.controls > 0))
        dialog.nameEdited = false
        dialog.applyAfter = true
        const at = dialog.gameChoices.indexOf(app)
        gameSelect.currentIndex = at >= 0 ? at : 0
        orientation.currentIndex = 0
        nameField.text = dialog.suggestedName()
        dialog.open()
    }

    function choose(index: int) {
        dialog.chosen = index
        dialog.source = "template"
        if (!dialog.nameEdited)
            nameField.text = dialog.suggestedName()
    }

    function chooseKind(blank: bool) {
        const at = dialog.templates.findIndex(each => (each.controls === 0) === blank)
        if (at >= 0)
            dialog.choose(at)
    }

    function suggestedName(): string {
        const base = dialog.current === null || dialog.current.controls === 0
                     ? qsTr("New profile", "name of a new blank profile") : dialog.current.name
        const taken = ProfileLibrary.entries.map(entry => entry.name)
        if (!taken.includes(base))
            return base
        for (let number = 2; ; ++number) {
            const candidate = base + " " + number
            if (!taken.includes(candidate))
                return candidate
        }
    }

    function finish(id: string, applied: bool, previous: string) {
        const device = dialog.target
        dialog.close()
        if (applied && device !== null)
            dialog.usedOn(id, device.serial, device.name, previous)
        const editing = device !== null && DeviceManager.editProfile(device.serial, id)
        dialog.created(id, editing)
    }

    function create() {
        dialog.failure = ""
        if (dialog.current === null || nameField.text.trim() === "")
            return
        const device = dialog.applyAfter ? dialog.target : null
        if (device === null) {
            const id = ProfileLibrary.createFromTemplate(dialog.current.id, nameField.text, dialog.game,
                                                         dialog.portrait)
            if (id === "") {
                dialog.failure = qsTr("The profile could not be created.")
                return
            }
            dialog.finish(id, false, "")
            return
        }
        const made = ProfileLibrary.createAndApply(dialog.current.id, nameField.text, dialog.game, dialog.portrait,
                                                   device.serial)
        if ((made.id ?? "") === "") {
            dialog.failure = qsTr("The profile could not be created.")
            return
        }
        dialog.finish(made.id, made.applied === true, made.previous ?? "")
    }

    function primaryAction() {
        if (dialog.source === "template" && createButton.enabled)
            dialog.create()
    }

    title: qsTr("New profile")
    subtitle: [dialog.game, dialog.runningOn].filter(part => part !== "").join(" · ")
    iconName: "layers"
    tone: "orange"
    implicitWidth: Math.min(Theme.size.newProfileDialog, dialog.room > 0 ? dialog.room : Theme.size.newProfileDialog)

    footer: Item {
        implicitHeight: buttons.implicitHeight + Theme.size.dialogFootTop + Theme.size.dialogFootBottom

        Row {
            id: buttons

            anchors.right: parent.right
            anchors.rightMargin: Theme.size.dialogPadding
            y: Theme.size.dialogFootTop
            spacing: Theme.space.sm

            Button {
                objectName: "reject"
                small: true
                text: qsTr("Cancel")
                onClicked: dialog.reject()
            }

            Button {
                id: createButton

                objectName: "accept"
                visible: dialog.source === "template"
                small: true
                tone: "primary"
                text: dialog.target !== null && dialog.applyAfter ? qsTr("Create and edit") : qsTr("Create")
                enabled: dialog.current !== null && nameField.text.trim() !== ""
                onClicked: dialog.create()
            }

            Button {
                objectName: "installCommunity"
                visible: dialog.source === "community"
                small: true
                tone: "primary"
                text: qsTr("Install")
                enabled: false
            }
        }
    }

    component FieldLabel: Text {
        width: parent ? parent.width : 0
        textFormat: Text.PlainText
        color: Theme.colors.textSecondary
        font: Theme.type.cap.font
    }

    component SourceItem: ListRow {
        id: sourceItem

        property string badge

        width: parent ? parent.width : implicitWidth
        height: Theme.size.settingCompact
        focusPolicy: Qt.StrongFocus
        opacity: enabled ? 1 : Theme.disabledOpacity
        Accessible.role: Accessible.PageTab
        Accessible.name: sourceItem.badge !== "" ? qsTr("%1 (%2)").arg(sourceItem.text).arg(sourceItem.badge)
                                                 : sourceItem.text
        Keys.onReturnPressed: sourceItem.clicked()
        Keys.onEnterPressed: sourceItem.clicked()

        Chip {
            visible: sourceItem.badge !== ""
            text: sourceItem.badge
        }
    }

    Flickable {
        id: scroller

        x: -Theme.size.ringRoom
        y: -Theme.size.ringRoom
        width: dialog.availableWidth + 2 * Theme.size.ringRoom
        implicitHeight: Math.min(body.implicitHeight, Theme.size.newProfileBody)
        height: implicitHeight + 2 * Theme.size.ringRoom
        contentWidth: width
        contentHeight: body.implicitHeight + 2 * Theme.size.ringRoom
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        T.ScrollBar.vertical: ScrollBar {}

        Flow {
            id: body

            x: Theme.size.ringRoom
            y: Theme.size.ringRoom
            width: scroller.width - 2 * Theme.size.ringRoom
            spacing: dialog.sideGap

            Column {
                objectName: "profileSources"
                width: dialog.narrow ? body.width : dialog.navWidth
                spacing: Theme.space.sm - Theme.space.xxs

                SourceItem {
                    objectName: "sourceTemplate"
                    iconName: "layout"
                    text: qsTr("From a template")
                    current: dialog.source === "template" && !dialog.blankChosen
                    onClicked: dialog.chooseKind(false)
                }

                SourceItem {
                    objectName: "sourceCommunity"
                    iconName: "github"
                    text: qsTr("Community profiles")
                    badge: qsTr("Coming soon")
                    current: dialog.source === "community"
                    onClicked: dialog.source = "community"
                }

                SourceItem {
                    objectName: "sourceBlank"
                    iconName: "plus"
                    text: qsTr("Blank")
                    current: dialog.source === "template" && dialog.blankChosen
                    onClicked: dialog.chooseKind(true)
                }

                SourceItem {
                    objectName: "importProfile"
                    visible: dialog.importable
                    iconName: "import"
                    text: qsTr("Import from file…")
                    onClicked: {
                        dialog.close()
                        dialog.importRequested()
                    }
                }
            }

            Grid {
                objectName: "templates"
                visible: dialog.source === "template"
                columns: 3
                spacing: Theme.space.sm

                Repeater {
                    model: dialog.templates

                    delegate: T.AbstractButton {
                        id: tile

                        required property var modelData
                        required property int index
                        readonly property bool selected: index === dialog.chosen
                        readonly property bool blank: modelData.controls === 0

                        objectName: "templateTile"
                        width: dialog.tileWidth
                        implicitHeight: Theme.size.templateThumb + tileLabel.implicitHeight
                        padding: 0
                        hoverEnabled: true
                        focusPolicy: Qt.StrongFocus
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: modelData.name
                        Accessible.description: modelData.controls === 0
                                                ? qsTr("No keys yet")
                                                : modelData.includes.join(" · ")
                        Accessible.checkable: true
                        Accessible.checked: selected
                        checked: selected
                        Keys.onReturnPressed: tile.clicked()
                        Keys.onEnterPressed: tile.clicked()
                        onClicked: dialog.choose(index)
                        onDoubleClicked: {
                            dialog.choose(index)
                            dialog.create()
                        }

                        background: Item {
                            GlassPanel {
                                anchors.fill: parent
                                level: GlassPanel.Card
                                radius: Theme.radius.lg
                                hovered: tile.hovered
                            }

                            FocusRing {
                                visible: tile.visualFocus
                                baseRadius: Theme.radius.lg
                            }
                        }

                        SelectRing {
                            visible: tile.selected
                            baseRadius: Theme.radius.lg
                        }

                        contentItem: Column {
                            Item {
                                width: tile.width
                                height: Theme.size.templateThumb

                                MappingPreview {
                                    anchors.fill: parent
                                    visible: !tile.blank
                                    topOnly: true
                                    radius: Theme.radius.lg
                                    markers: dialog.portrait ? tile.modelData.portraitMarkers : tile.modelData.markers
                                    portrait: dialog.portrait
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    visible: tile.blank
                                    topLeftRadius: Theme.radius.lg
                                    topRightRadius: Theme.radius.lg
                                    color: Theme.glass.well

                                    Icon {
                                        anchors.centerIn: parent
                                        name: "plus"
                                        color: Theme.colors.textTertiary
                                    }
                                }
                            }

                            Text {
                                id: tileLabel

                                width: tile.width
                                leftPadding: Theme.space.md - Theme.space.xxs
                                rightPadding: Theme.space.md - Theme.space.xxs
                                topPadding: Theme.space.sm
                                bottomPadding: Theme.space.sm
                                textFormat: Text.PlainText
                                text: tile.modelData.name
                                color: Theme.colors.textPrimary
                                font: Theme.type.label.font
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }

            Column {
                objectName: "communitySource"
                visible: dialog.source === "community"
                width: dialog.narrow ? body.width : body.width - dialog.navWidth - dialog.sideGap
                spacing: Theme.space.sm

                Row {
                    width: parent.width
                    spacing: Theme.space.sm

                    SearchField {
                        width: parent.width - soonChip.width - parent.spacing
                        enabled: false
                        placeholderText: qsTr("Search profile packs on GitHub")
                    }

                    Chip {
                        id: soonChip

                        anchors.verticalCenter: parent.verticalCenter
                        tone: "info"
                        text: qsTr("Coming soon")
                    }
                }

                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: qsTr("Profile packs shared on GitHub will be listed here with their repository, author, game "
                               + "and stars. Before installing one you will see its keys and the permissions it needs.")
                    color: Theme.colors.textSecondary
                    font: Theme.type.small.font
                }
            }

            Column {
                visible: dialog.source !== "community"
                width: dialog.narrow ? body.width : dialog.sideWidth
                spacing: Theme.space.md - Theme.space.xxs

                FieldLabel {
                    text: qsTr("Name")
                }

                TextField {
                    id: nameField

                    objectName: "newProfileName"
                    width: parent.width
                    maximumLength: 64
                    selectByMouse: true
                    Accessible.name: qsTr("Name")
                    onTextEdited: dialog.nameEdited = true
                    onAccepted: dialog.primaryAction()
                }

                FieldLabel {
                    topPadding: Theme.space.xs
                    text: qsTr("Linked game")
                }

                Select {
                    id: gameSelect

                    objectName: "newProfileGame"
                    width: parent.width
                    model: dialog.gameChoices.map(app => app === "" ? qsTr("No game") : app)
                    Accessible.name: qsTr("Linked game")
                    onActivated: index => currentIndex = index
                }

                FieldLabel {
                    topPadding: Theme.space.xs
                    text: qsTr("Orientation")
                }

                SegmentedControl {
                    id: orientation

                    objectName: "newProfileOrientation"
                    small: true
                    model: [qsTr("Landscape"), qsTr("Portrait")]
                    Accessible.name: qsTr("Orientation")
                    onActivated: index => currentIndex = index
                }

                Checkbox {
                    objectName: "applyAfterCreate"
                    width: parent.width
                    visible: dialog.target !== null
                    topPadding: Theme.space.sm
                    text: dialog.target !== null ? qsTr("Use on %1 once created").arg(dialog.target.name) : ""
                    checkState: dialog.applyAfter ? Qt.Checked : Qt.Unchecked
                    onToggled: checked => dialog.applyAfter = checked
                }

                Text {
                    objectName: "newProfileFailure"
                    width: parent.width
                    visible: dialog.problem !== ""
                    textFormat: Text.PlainText
                    text: dialog.problem
                    color: Theme.colors.dangerText
                    font: Theme.type.cap.font
                    wrapMode: Text.Wrap
                }
            }
        }
    }
}

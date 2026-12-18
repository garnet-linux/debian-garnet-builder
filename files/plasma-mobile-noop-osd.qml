// Plasma Mobile shows its own volume/brightness OSDs. Keep the generic
// Plasma OSD service loaded by the shell, but make it invisible so the
// desktop-style OSD does not appear as a second overlay.
import QtQuick
import org.kde.plasma.core as PlasmaCore

PlasmaCore.Dialog {
    location: PlasmaCore.Types.Floating
    type: PlasmaCore.Dialog.OnScreenDisplay
    outputOnly: true

    visible: false
    opacity: 0
    width: 0
    height: 0

    property int timeout: 0
    property var osdValue
    property int osdMaxValue: 100
    property string osdAdditionalText: ""
    property string icon: ""
    property bool showingProgress: false

    mainItem: Item {
        width: 0
        height: 0
    }
}

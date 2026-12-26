import QtQuick
import qs.Commons as Commons
import qs.Ui
import "Visualizers.js" as Visualizers

// Right-click dropdown for the bar visualizer showing all Cliamp presets
// with a miniature graphic preview beside each name.
PopupCard {
  id: menu

  property var strings: null
  property string popupScale: "auto"
  property string activePreset: "Rain"
  property var presets: Visualizers.FALLBACK_PRESETS
  property string themeId: "default"
  property var themesMap: ({})

  function resolveThemeId(rawId, themesMap) {
    if (typeof rawId === "string" && themesMap && Object.prototype.hasOwnProperty.call(themesMap, rawId)) {
      return rawId
    }
    return "default"
  }

  readonly property string resolvedThemeId: menu.resolveThemeId(menu.themeId, menu.themesMap)
  readonly property var activeTheme: (menu.themesMap && Object.prototype.hasOwnProperty.call(menu.themesMap, menu.resolvedThemeId))
    ? menu.themesMap[menu.resolvedThemeId]
    : null
  readonly property bool tCustom: menu.resolvedThemeId === "tui" && menu.activeTheme !== null
  readonly property color tBg: menu.tCustom ? Commons.Color.background : Commons.Color.popups.background
  readonly property color tSurface: Commons.Color.popups.background
  readonly property color tBorder: menu.tCustom
    ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.50)
    : Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.42)
  readonly property color tText: Commons.Color.popups.text
  readonly property color tAccent: Commons.Color.accent
  readonly property string tFont: menu.tCustom
    ? String(menu.activeTheme.fontFamily || "JetBrainsMono Nerd Font")
    : Commons.Style.font.family
  readonly property int tRadius: menu.tCustom ? Math.max(0, Number(menu.activeTheme.radius || 0)) : Commons.Style.cornerRadius
  readonly property int tBorderWidth: menu.tCustom ? Math.max(0, Number(menu.activeTheme.borderWidth || 1)) : 1
  readonly property var tVisColors: null

  readonly property real screenDpr: {
    var d = Number(menu.devicePixelRatio) || 0
    if (d <= 0 && menu.anchorWindow) d = Number(menu.anchorWindow.devicePixelRatio) || 1.0
    return Math.max(1.0, d || 1.0)
  }
  readonly property real popupScaleFactor: {
    var preset = String(menu.popupScale || "auto").toLowerCase()
    if (preset === "compact") return 0.85
    if (preset === "normal") return 1.0
    if (preset === "large") return 1.18
    var w = menu.screenW > 0 ? menu.screenW : 1920
    var h = menu.screenH > 0 ? menu.screenH : 1080
    var resRatio = Math.min(w / 1920.0, h / 1080.0)
    var curve = resRatio < 1.0
      ? (0.80 + (resRatio - 0.65) * 0.57)
      : (1.0 + (resRatio - 1.0) * 0.42)
    var dprAdj = menu.screenDpr >= 1.75 ? 0.94 : (menu.screenDpr >= 1.35 ? 0.97 : 1.0)
    return Math.max(0.78, Math.min(1.26, curve * dprAdj))
  }
  function sc(px) {
    return Math.max(1, Math.round(Commons.Style.space(px) * menu.popupScaleFactor))
  }

  signal presetSelected(string name)

  function tr(key, fallback) {
    return strings ? strings.t(key) : (fallback || key)
  }

  padding: 0
  contentWidth: menu.fittedContentWidth(Math.max(Commons.Style.space(228), menu.sc(268)))
  contentHeight: menu.cappedContentHeight(
    Math.min(
      menu.sc(420),
      menu.availableCardHeight > 0 ? Math.round(menu.availableCardHeight * 0.68) : menu.sc(420)
    )
  )
  borderSpec: Commons.Border.flat(menu.tBorder, menu.tBorderWidth)

  onOpenChanged: {
    if (open) {
      var idx = (presets || []).indexOf(activePreset)
      if (idx >= 0) {
        Qt.callLater(function() {
          if (menu.open) presetList.positionViewAtIndex(idx, ListView.Center)
        })
      }
    }
  }

  Rectangle {
    anchors.fill: parent
    radius: menu.tRadius
    color: menu.tCustom ? menu.tBg : "transparent"

  Item {
    id: menuBody
    anchors.fill: parent
    anchors.margins: menu.sc(10)
    LayoutMirroring.enabled: Commons.I18n.rightToLeft
    LayoutMirroring.childrenInherit: true

    readonly property var baseSample: [0.42, 0.78, 0.96, 0.84, 0.62, 0.92, 0.74, 0.56, 0.82, 0.60, 0.44, 0.32]

    // Header: title + active preset name
    Row {
      id: headerRow
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      height: Commons.Style.space(24)
      spacing: Commons.Style.space(8)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: menu.tr("menu.visualizerTitle", "Visualizer")
        color: menu.tText
        font.family: menu.tFont
        font.pixelSize: Commons.Style.font.body
        font.bold: true
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(Commons.Style.space(40), parent.width - Commons.Style.space(86))
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: menu.activePreset
        color: menu.tAccent
        font.family: menu.tFont
        font.pixelSize: Commons.Style.font.caption
        font.bold: true
      }
    }

    Rectangle {
      id: headerSep
      anchors.top: headerRow.bottom
      anchors.topMargin: Commons.Style.space(6)
      anchors.left: parent.left
      anchors.right: parent.right
      height: 1
      color: menu.tCustom
        ? menu.tBorder
        : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
    }

    ListView {
      id: presetList
      anchors.top: headerSep.bottom
      anchors.topMargin: Commons.Style.space(6)
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      clip: true
      spacing: Commons.Style.space(3)
      boundsBehavior: Flickable.StopAtBounds
      model: menu.presets

      delegate: Rectangle {
        id: presetRow
        required property var modelData
        required property int index

        readonly property string presetName: String(modelData || "")
        readonly property bool isActive: presetName === menu.activePreset
        readonly property bool hovered: rowMouse.containsMouse

        width: presetList.width
        height: Math.max(Commons.Style.space(30), menu.sc(34))
        radius: menu.tCustom ? menu.tRadius : Math.max(4, Commons.Style.cornerRadius - 2)
        color: isActive
          ? Qt.rgba(menu.tAccent.r, menu.tAccent.g, menu.tAccent.b, 0.16)
          : (hovered
              ? (menu.tCustom ? Qt.lighter(menu.tSurface, 1.18) : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10))
              : (menu.tCustom ? menu.tSurface : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.03)))
        border.width: isActive ? menu.tBorderWidth : (menu.tCustom ? menu.tBorderWidth : 0)
        border.color: isActive
          ? Qt.rgba(menu.tAccent.r, menu.tAccent.g, menu.tAccent.b, 0.65)
          : menu.tBorder

        MouseArea {
          id: rowMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: menu.presetSelected(presetRow.presetName)
        }

        Row {
          anchors.fill: parent
          anchors.leftMargin: Commons.Style.space(6)
          anchors.rightMargin: Commons.Style.space(8)
          spacing: Commons.Style.space(10)

          // Small live-rendered graphic preview of this visualizer preset
          Rectangle {
            id: previewFrameBox
            width: Commons.Style.space(52)
            height: Commons.Style.space(22)
            radius: menu.tCustom ? Math.min(menu.tRadius, Commons.Style.space(4)) : Commons.Style.space(4)
            anchors.verticalCenter: parent.verticalCenter
            color: menu.tCustom ? menu.tBg : Qt.rgba(0, 0, 0, 0.28)
            border.width: menu.tBorderWidth
            border.color: presetRow.isActive
              ? Qt.rgba(menu.tAccent.r, menu.tAccent.g, menu.tAccent.b, 0.55)
              : (menu.tCustom ? menu.tBorder : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10))

            Canvas {
              id: previewCanvas
              anchors.fill: parent
              anchors.margins: Commons.Style.space(2)
              antialiasing: true

              property int tick: 18
              property var previewState: ({ peaks: [0.55, 0.88, 0.98, 0.90, 0.72, 0.95, 0.82, 0.68, 0.88, 0.70, 0.56, 0.42] })

              function sampleBarsFor(t) {
                var out = []
                for (var i = 0; i < menuBody.baseSample.length; i++) {
                  var b = menuBody.baseSample[i]
                  var mod = 0.82 + 0.24 * Math.sin(t * 0.22 + i * 0.85)
                  out.push(Math.max(0.12, Math.min(1.0, b * mod)))
                }
                return out
              }

              Timer {
                interval: 55
                repeat: true
                running: menu.open && presetRow.hovered && presetRow.presetName !== "None" && !Commons.Style.reduceMotion
                onTriggered: {
                  previewCanvas.tick += 1
                  previewCanvas.requestPaint()
                }
              }

              Connections {
                target: Commons.Color
                function onAccentChanged() { previewCanvas.requestPaint() }
              }

              Connections {
                target: menu
                function onResolvedThemeIdChanged() { previewCanvas.requestPaint() }
                function onThemesMapChanged() { previewCanvas.requestPaint() }
              }

              onWidthChanged: if (width > 0 && height > 0) requestPaint()
              onHeightChanged: if (width > 0 && height > 0) requestPaint()

              onPaint: {
                if (width <= 0 || height <= 0) return
                Visualizers.paint(
                  presetRow.presetName,
                  getContext("2d"),
                  width,
                  height,
                  12,
                  5,
                  sampleBarsFor(tick),
                  presetRow.presetName === "None" ? 0 : 0.78,
                  tick,
                  menu.tText,
                  menu.tAccent,
                  previewState,
                  menu.tVisColors
                )
              }
            }
          }

          Text {
            width: Math.max(Commons.Style.space(60), parent.width - previewFrameBox.width - checkSlot.width - Commons.Style.space(20))
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: presetRow.presetName
            color: presetRow.isActive || presetRow.hovered ? menu.tAccent : menu.tText
            font.family: menu.tFont
            font.pixelSize: Commons.Style.font.bodySmall
            font.bold: presetRow.isActive
          }

          Item {
            id: checkSlot
            width: Commons.Style.space(16)
            height: Commons.Style.space(16)
            anchors.verticalCenter: parent.verticalCenter

            Text {
              anchors.centerIn: parent
              visible: presetRow.isActive
              textFormat: Text.PlainText
              text: "\u{F012C}"
              color: menu.tAccent
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.bodySmall
              font.bold: true
            }
          }
        }
      }
    }
  }
  }
}

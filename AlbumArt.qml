import QtQuick
import QtQuick.Effects
import Quickshell
import qs.Commons as Commons

// Rounded album artwork cover that ONLY loads verified local cache files
// produced by art_cache.py (destination-validated, transfer-capped, magic-checked),
// with DPR-bounded decoding and a themed glyph fallback.
Item {
  id: artRoot

  property string artUrl: ""
  property bool activeLoad: true
  property real cornerRadius: Commons.Style.space(6)
  property color fallbackBackground: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
  property color borderColor: "transparent"
  property int borderWidth: 0
  property string fallbackIcon: "\u{F0387}"
  property color fallbackIconColor: Commons.Color.popups.text
  property int fallbackIconSize: Commons.Style.font.subtitle
  property string fontFamily: Commons.Style.font.family
  property bool showFallback: true
  property bool cacheImage: true

  readonly property string artCacheDirPrefix: {
    var home = String(Quickshell.env("HOME") || "")
    return home !== "" ? ("file://" + home + "/.cache/omarchy/cliamp-popup/art/") : ""
  }

  function sanitizeLocalCacheUrl(raw) {
    var s = String(raw || "").trim()
    if (s === "" || s.length > 512 || artCacheDirPrefix === "") return ""
    if (s.indexOf(artCacheDirPrefix) !== 0) return ""
    var leaf = s.slice(artCacheDirPrefix.length)
    if (!/^[0-9a-f]{32}\.(?:jpg|png|webp|gif)$/.test(leaf)) return ""
    return s
  }

  readonly property string safeUrl: activeLoad ? sanitizeLocalCacheUrl(artUrl) : ""
  readonly property bool sized: width > 0 && height > 0
  readonly property int maxDecodePx: 512
  readonly property bool ready: safeUrl !== "" && picture.status === Image.Ready

  // Fallback surface + icon shown while loading or when the track has no artwork
  Rectangle {
    anchors.fill: parent
    radius: artRoot.cornerRadius
    color: artRoot.fallbackBackground
    visible: artRoot.showFallback && !artRoot.ready

    Text {
      anchors.centerIn: parent
      visible: artRoot.fallbackIcon !== ""
      textFormat: Text.PlainText
      text: artRoot.fallbackIcon
      color: artRoot.fallbackIconColor
      font.family: artRoot.fontFamily
      font.pixelSize: artRoot.fallbackIconSize
    }
  }

  Image {
    id: picture
    anchors.fill: parent
    visible: false
    source: artRoot.sized ? artRoot.safeUrl : ""
    sourceSize.width: artRoot.sized ? Math.min(artRoot.maxDecodePx, Math.max(1, Math.ceil(artRoot.width * Screen.devicePixelRatio))) : 0
    sourceSize.height: artRoot.sized ? Math.min(artRoot.maxDecodePx, Math.max(1, Math.ceil(artRoot.height * Screen.devicePixelRatio))) : 0
    fillMode: Image.PreserveAspectCrop
    asynchronous: true
    cache: artRoot.cacheImage
    smooth: true
  }

  Item {
    id: roundMask
    anchors.fill: parent
    visible: false
    // Keep layer enabled permanently so MultiEffect never drops its mask.
    layer.enabled: true

    Rectangle {
      anchors.fill: parent
      radius: artRoot.cornerRadius
      color: "black"
    }
  }

  MultiEffect {
    anchors.fill: parent
    visible: opacity > 0.01
    opacity: artRoot.ready ? 1 : 0
    source: picture
    maskEnabled: true
    maskSource: roundMask
    maskThresholdMin: 0.5
    maskSpreadAtMin: 1.0

    Behavior on opacity {
      NumberAnimation {
        duration: Commons.Style.duration(160)
        easing.type: Easing.OutCubic
      }
    }
  }

  Rectangle {
    anchors.fill: parent
    radius: artRoot.cornerRadius
    color: "transparent"
    visible: artRoot.borderWidth > 0 && (artRoot.ready || artRoot.showFallback)
    border.width: artRoot.borderWidth
    border.color: artRoot.borderColor
  }
}

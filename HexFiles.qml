import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "ImagePickerModel.js" as ImagePickerModel

// hex — выбор обоев и тем райса HEX (свой): окно терминала с «$ ls -la <папка>». Слева список с правами, размером и
// датой, справа превью: сперва растром в цветах профиля, затем проявляется настоящим (shaders/hxdither.frag); под ним —
// «$ file <имя>» с размером картинки, у темы — её цвета. Клавиши: ↑ ↓ / j k, PgUp / PgDn, Home / End, [ ] — все /
// статичные / живые, / — поиск («| grep …»; у тем набор ищет сразу, движение — Ctrl+J / Ctrl+K), Enter — поставить, Esc.
Item {
  id: hf
  required property var picker   // ImagePicker.qml: imageArray, selectedIndex, select(), applySelected(), cancel()
  HxPal { id: pal }

  function focusIn() { keys.forceActiveFocus() }

  readonly property int rh: pal.size + 7
  TextMetrics { id: ch; font.family: pal.font; font.pixelSize: pal.size; text: "0000000000" }
  readonly property real cw: ch.advanceWidth / 10
  component T: Text {
    font.family: pal.font; font.pixelSize: pal.size
    color: pal.fg
    textFormat: Text.PlainText
    height: hf.rh; verticalAlignment: Text.AlignVCenter
  }

  // ── список ──
  readonly property var all: picker.imageArray || []
  readonly property var shown: {
    var f = picker.effFilter, out = []
    for (var i = 0; i < all.length; i++) if (picker.itemMatches(i)) out.push(i)
    return out
  }
  readonly property int at: shown.indexOf(picker.selectedIndex)
  readonly property var current: at >= 0 ? all[picker.selectedIndex] : null
  function move(d) { if (shown.length) picker.select(shown[Math.max(0, Math.min(shown.length - 1, at + d))]) }

  readonly property string home: Quickshell.env("HOME")
  readonly property bool themes: all.length > 0 && all[0].filePath.indexOf("/theme-selector/") !== -1
  function base(p) { return p.split("/").pop() }
  function name(img) { return themes ? img.fileName.replace(/\.[^.]+$/, "") : img.fileName }
  readonly property string dir: {
    if (themes) return "~/.config/omarchy/themes"
    var p = current ? current.filePath : all.length ? all[0].filePath : picker.imageDirs.split("\n")[0] + "/x"
    p = p.slice(0, p.lastIndexOf("/"))
    return p.indexOf(home) === 0 ? "~" + p.slice(home.length) : p
  }

  // права, размер и дата — одним stat на всё; у тем — их каталоги, а не картинки-превью
  property var stats: ({})
  property real total: 0
  function human(n) { return n < 1024 ? String(n) : n < 1048576 ? Math.round(n / 1024) + "K" : (n / 1048576).toFixed(n < 10485760 ? 1 : 0) + "M" }
  Process {
    id: stat
    stdout: StdioCollector {
      onStreamFinished: {
        var m = {}, sum = 0, rows = text.split("\n")
        for (var i = 0; i < rows.length; i++) {
          var c = rows[i].split("\t")
          if (c.length < 4) continue
          var key = hf.themes ? hf.base(c[3]) : c[3]
          if (m[key]) continue
          sum += Number(c[1])
          m[key] = [c[0], hf.themes ? "-" : hf.human(Number(c[1])), Qt.locale("en_US").toString(new Date(Number(c[2]) * 1000), "MMM dd HH:mm")]
        }
        hf.stats = m; hf.total = sum
      }
    }
  }
  function ask() {
    if (!all.length) return
    var paths = []
    for (var i = 0; i < all.length; i++) {
      if (themes) paths.push(home + "/.config/omarchy/themes/" + name(all[i]), "/usr/share/omarchy/themes/" + name(all[i]))
      else paths.push(all[i].filePath)
    }
    stat.running = false
    stat.command = ["stat", "-L", "--printf", "%A\\t%s\\t%Y\\t%n\\n", "--"].concat(paths)
    stat.running = true
  }
  onAllChanged: Qt.callLater(ask)   // после того, как пересчитается themes
  Component.onCompleted: { ask(); settle.restart() }

  // ── выбранное: превью, file, цвета темы ──
  property string about: ""
  property var swatch: []
  property var loaded: null
  onCurrentChanged: settle.restart()
  Timer {
    id: settle; interval: 70
    onTriggered: {
      hf.loaded = hf.current
      hf.about = ""; hf.swatch = []
      if (!hf.current) return
      probe.running = false
      var n = hf.name(hf.current)
      probe.command = hf.themes
        ? ["sh", "-c", "for d in \"$1\" \"$2\"; do [ -f \"$d/colors.toml\" ] && exec cat \"$d/colors.toml\"; done", "sh", hf.home + "/.config/omarchy/themes/" + n, "/usr/share/omarchy/themes/" + n]
        : ["file", "-Lb", "--", hf.current.filePath]
      probe.running = true
    }
  }
  Process {
    id: probe
    stdout: StdioCollector {
      onStreamFinished: {
        if (!hf.themes) { hf.about = text.trim(); return }
        var c = {}, re = /^\s*(\w+)\s*=\s*["'](#[0-9a-fA-F]{6})/gm, m
        while ((m = re.exec(text))) c[m[1]] = m[2]
        var out = []
        for (var i = 0; i < 16; i++) if (c["color" + i]) out.push(c["color" + i])
        if (!out.length) out = ["background", "red", "orange", "yellow", "green", "cyan", "blue", "purple", "magenta", "foreground"].filter(k => c[k]).map(k => c[k])
        hf.swatch = out
        hf.about = ["background", "foreground", "accent"].filter(k => c[k]).map(k => k + " " + c[k]).join("  ")
      }
    }
  }

  // ── клавиши ──
  property bool grep: false
  readonly property bool typing: picker.filterable || grep
  Item {
    id: keys
    focus: true
    Keys.onPressed: function(e) {
      var ctrl = (e.modifiers & Qt.ControlModifier) !== 0, p = hf.picker, free = !hf.typing || ctrl
      e.accepted = true
      if (e.key === Qt.Key_Escape) { if (p.filterText || hf.grep) { p.updateFilter(""); hf.grep = false } else p.cancel() }
      else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { if (hf.current) p.applySelected() }
      else if (e.key === Qt.Key_Down || e.key === Qt.Key_Tab || (free && p.keyIs(e, "j"))) hf.move(1)
      else if (e.key === Qt.Key_Up || e.key === Qt.Key_Backtab || (free && p.keyIs(e, "k"))) hf.move(-1)
      else if (e.key === Qt.Key_PageDown) hf.move(list.rows - 1)
      else if (e.key === Qt.Key_PageUp) hf.move(1 - list.rows)
      else if (e.key === Qt.Key_Home) hf.move(-hf.shown.length)
      else if (e.key === Qt.Key_End) hf.move(hf.shown.length)
      else if (p.hasLive && (p.keyIs(e, "[") || p.keyIs(e, "]"))) p.stepLiveMode(p.keyIs(e, "]") ? 1 : -1)
      else if (!hf.typing && (e.text === "/" || e.nativeScanCode === 61)) hf.grep = true
      else if (hf.typing && Util.editsFilter(e, p.filterText)) p.updateFilter(Util.editedFilter(e, p.filterText))
      else if (hf.typing && !ctrl && e.text.length === 1 && e.text.charCodeAt(0) >= 32 && e.text.charCodeAt(0) !== 127) p.updateFilter(p.filterText + e.text)
      else e.accepted = false
    }
  }

  // ── окно ──
  Rectangle {
    id: win
    anchors.centerIn: parent
    width: Math.min(parent.width - 60, Math.round(hf.cw * 176)); height: Math.min(parent.height - 90, hf.rh * 32)
    color: pal.alpha(pal.bg, 0.97)
    border { width: 1; color: pal.accent }
    MouseArea { anchors.fill: parent; onWheel: w => hf.move(w.angleDelta.y < 0 ? 1 : -1) }

    Row {
      x: hf.cw * 2; y: 8
      T { text: "$ "; color: pal.okay; font.bold: true }
      T { text: "ls -la "; color: pal.dim }
      T { text: hf.dir; color: pal.bright; elide: Text.ElideMiddle; width: Math.min(implicitWidth, win.width * 0.5) }
      T { visible: hf.typing; text: " | grep "; color: pal.dim }
      T { visible: hf.typing; text: hf.picker.filterText; color: pal.bright }
      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        visible: hf.typing
        width: hf.cw; height: pal.size + 3; color: pal.accent
      }
    }
    // все / статичные / живые
    Row {
      visible: hf.picker.hasLive
      anchors { right: parent.right; rightMargin: hf.cw * 2 }
      y: 8; spacing: hf.cw
      Repeater {
        model: hf.picker.liveModes
        T {
          required property string modelData
          readonly property bool on: hf.picker.liveMode === modelData
          text: on ? "[" + modelData + "]" : " " + modelData + " "
          color: on ? pal.accent : pal.dim
          MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { hf.picker.liveMode = parent.modelData; hf.picker.updateFilter(hf.picker.filterText) } }
        }
      }
    }
    T {
      x: hf.cw * 2; y: 8 + hf.rh
      text: "total " + (hf.themes ? hf.all.length : hf.human(hf.total)) + "   " + (hf.at + 1) + "/" + hf.shown.length
      color: pal.dim
    }

    ListView {
      id: list
      readonly property int rows: Math.floor((win.height - 8 - hf.rh * 3.5 - 8) / hf.rh)
      x: hf.cw; y: 8 + hf.rh * 2
      width: Math.round(hf.cw * 66); height: rows * hf.rh
      interactive: false; clip: true
      model: hf.shown.length
      currentIndex: hf.at
      highlightFollowsCurrentItem: false
      onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
      onCountChanged: if (hf.at >= 0) positionViewAtIndex(hf.at, ListView.Contain)
      delegate: Rectangle {
        id: row
        required property int index
        readonly property var img: hf.all[hf.shown[index]] || { filePath: "", fileName: "" }
        readonly property var st: hf.stats[hf.themes ? hf.name(img) : img.filePath] || ["----------", "?", ""]
        readonly property bool on: index === hf.at
        readonly property bool now: img.filePath !== "" && img.filePath === hf.picker.selectedImage
        width: list.width; height: hf.rh
        color: on ? pal.mix(pal.panel, pal.accent, 0.16) : "transparent"
        T { text: "▌"; color: pal.accent; visible: row.on }
        T { x: hf.cw * 1.5; text: row.st[0]; color: pal.dim }
        T { x: hf.cw * 12.5; width: hf.cw * 5; horizontalAlignment: Text.AlignRight; text: row.st[1]; color: pal.accent2 }
        T { x: hf.cw * 19; text: row.st[2]; color: pal.dim }
        T {
          x: hf.cw * 32.5; width: parent.width - x - hf.cw * (row.now ? 6 : 1)
          text: hf.name(row.img) + (hf.themes ? "/" : ""); elide: Text.ElideMiddle
          color: row.now ? pal.okay : hf.themes || ImagePickerModel.isLive(row.img.filePath) ? pal.accent : row.on ? pal.bright : pal.fg
          font.bold: row.on
        }
        T { visible: row.now; anchors.right: parent.right; anchors.rightMargin: hf.cw; text: "<now"; color: pal.okay }
        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: if (row.on) hf.picker.applySelected(); else hf.picker.select(hf.shown[row.index])
        }
      }
      T {
        visible: hf.shown.length === 0
        x: hf.cw * 1.5
        text: hf.all.length ? "grep: no matches" : "ls: cannot access '" + hf.dir + "': no images"
        color: pal.alert
      }
    }
    Rectangle { x: list.x + list.width + hf.cw; y: list.y; width: 1; height: list.height; color: pal.line }

    // превью
    Item {
      id: pane
      x: list.x + list.width + hf.cw * 3; y: list.y
      width: win.width - x - hf.cw * 2; height: list.height
      Rectangle {
        id: frame
        width: parent.width; height: Math.min(Math.round(width / 1.6), parent.height - hf.rh * 5)
        color: pal.panel
        border { width: 1; color: pal.line }
        Image {
          id: shot
          anchors { fill: parent; margins: 1 }
          source: !hf.loaded ? "" : "file://" + (ImagePickerModel.isLive(hf.loaded.filePath) ? hf.loaded.thumbnailPath : hf.loaded.filePath)
          sourceSize.width: 1600
          fillMode: Image.PreserveAspectCrop
          asynchronous: true; mipmap: true; retainWhileLoading: true   // пока грузится новая — прежняя
          visible: fx.k >= 1
          layer.enabled: fx.k < 1
          onStatusChanged: if (status === Image.Ready) { if (pal.decode === "off") fx.k = 1; else reveal.restart() }
        }
        ShaderEffect {
          id: fx
          anchors.fill: shot
          visible: k < 1 && shot.status !== Image.Error
          property real k: 0
          property size size: Qt.size(width, height)
          property real cell: 3
          property color bg: pal.bg
          property color ink: pal.accent
          property variant src: shot
          fragmentShader: Qt.resolvedUrl("shaders/hxdither.frag.qsb")
          NumberAnimation { id: reveal; target: fx; property: "k"; from: 0; to: 1; duration: 520; easing.type: Easing.InQuad }
        }
        T { visible: shot.status === Image.Error; anchors.centerIn: parent; text: "cannot decode image"; color: pal.alert }
      }
      Column {
        y: frame.height + Math.round(hf.rh / 2)
        width: parent.width
        visible: hf.current !== null
        Row {
          T { text: "$ "; color: pal.okay; font.bold: true }
          T { text: hf.themes ? "cat " : "file "; color: pal.dim }
          T { text: hf.current ? hf.name(hf.current) + (hf.themes ? "/colors.toml" : "") : ""; color: pal.bright }
        }
        Text {
          width: parent.width
          text: hf.about; textFormat: Text.PlainText
          wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
          color: pal.fg; font.family: pal.font; font.pixelSize: pal.size
        }
        Item { width: 1; height: 6 }
        Row {
          Repeater { model: hf.swatch; Rectangle { required property var modelData; width: Math.round(hf.cw * 4); height: hf.rh; color: modelData } }
        }
      }
    }

    T {
      x: hf.cw * 2; y: win.height - hf.rh - 5
      text: "enter apply   " + (hf.typing ? "ctrl+j/k move   type to grep" : "j/k move   / grep") + (hf.picker.hasLive ? "   [ ] all, static, live" : "") + "   esc close"
      color: pal.dim
    }
  }
}

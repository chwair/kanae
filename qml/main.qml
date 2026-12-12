import QtQuick 2.15
import QtQuick.Controls.Basic 2.15
import QtQuick.Layouts 1.15
import QtQuick.Shapes 1.15
import com.kdab.kanae 1.0

ApplicationWindow {
    id: window
    visible: true
    width: 720
    height: 580
    minimumWidth: 720
    minimumHeight: 540
    maximumWidth: 1920
    maximumHeight: 1080
    title: "Kanae"
    flags: Qt.FramelessWindowHint | Qt.Window
    color: "transparent"

    // palette
    readonly property color clrBg:      "#0f0f0f"
    readonly property color clrSurface: "#161616"
    readonly property color clrSurf2:   "#1e1e1e"
    readonly property color clrBorder:  "#282828"
    readonly property color clrText:    "#dfdfdf"
    readonly property color clrText2:   "#686868"
    readonly property color clrMuted:   "#404040"
    readonly property color clrAccent:  "#bfbfbf"

    // fonts that exist on the running platform. naming a family the system lacks
    // (segoe ui / consolas off windows) makes qt enumerate every installed font
    // to resolve aliases, which cost ~0.8s of startup on macos.
    readonly property string uiFont: Qt.platform.os === "windows" ? "Segoe UI" : Qt.application.font.family
    readonly property string monoFont: Qt.platform.os === "windows" ? "Consolas" : Qt.platform.os === "osx" ? "Menlo" : "monospace"

    property bool coverOnSide: false
    property bool queueOpen: false
    property bool _resizing: false
    // spectrum visualizer toggle, mirrored from settings.json (on by default).
    readonly property bool visualizerOn: {
        try { return JSON.parse(library.settings_json.toString()).visualizer !== false }
        catch (e) { return true }
    }
    // crossfade config, mirrored from settings.json and pushed to the player
    // (which keeps its own copy so the audio thread never touches the library).
    readonly property bool _crossfadeOn: {
        try { return JSON.parse(library.settings_json.toString()).crossfade === true }
        catch (e) { return false }
    }
    readonly property real _crossfadeSecs: {
        try {
            var v = JSON.parse(library.settings_json.toString()).crossfade_secs
            return (typeof v === "number" && v > 0) ? v : 4.0
        } catch (e) { return 4.0 }
    }
    on_CrossfadeOnChanged:   player.setCrossfadeConfig(_crossfadeOn, _crossfadeSecs)
    on_CrossfadeSecsChanged: player.setCrossfadeConfig(_crossfadeOn, _crossfadeSecs)
    Timer { id: resizeEndTimer; interval: 50; onTriggered: window._resizing = false }
    onWidthChanged:  { _resizing = true; resizeEndTimer.restart() }
    onHeightChanged: { _resizing = true; resizeEndTimer.restart() }

    // backends
    PlayerController   { id: player }
    LibraryController  { id: library }

    // view state
    // "library" - browsable library grid in right panel
    // "album"   - track list in right panel
    property string _view:          "library"
    property bool   _fileMode:      false
    property bool   _showingCdView: false  // true when album view should show cd state (not file tracks)

    // when browsing a library album without yet loading it into the player:
    property string _browseDir: ""        // dir being previewed; "" = player owns the track list
    property string _browseAlbumName: "" // display name for the breadcrumb

    // tracks for the currently browsed library album (populated by library.browseAlbum).
    property var _browseTracks: {
        var j = library.album_tracks_json.toString()
        if (!j || j === "[]") return []
        try { return JSON.parse(j) } catch(e) { return [] }
    }

    // unified track list model: use browse data when previewing, player data when playing.
    property var _effectiveTracklist: {
        if (_browseDir !== "" && _browseTracks.length > 0) return _browseTracks
        if (player.total_tracks <= 0) return []
        var arr = []; var n = player.total_tracks
        for (var i = 0; i < n; i++) {
            arr.push({
                title:    (player.track_titles[i]  || "").toString(),
                artist:   (player.track_artists[i] || "").toString(),
                duration: (player.track_names[i]   || "").toString(),
                // empty for cd tracks, which cannot be queued.
                path:     (player.track_paths[i]   || "").toString()
            })
        }
        return arr
    }

    // grid/list toggle for library browser
    property bool _libUseGrid: true

    // omnibar search
    // _searchOpen drives the expand animation; results replace the library
    // grid's model only while there is something typed.
    property bool   _searchOpen:  false
    property string _searchQuery: ""
    readonly property bool _searchActive: _searchOpen && _searchQuery.length > 0

    // which album field the search matches; kept across open/close so a
    // repeated "search by artist" doesn't need re-picking every time.
    property string _searchFilter: "all"
    readonly property var _searchFilters: [
        { key: "all",    label: "All",     hint: "Search albums, artists, tracks\u2026" },
        { key: "album",  label: "Albums",  hint: "Search album titles\u2026" },
        { key: "artist", label: "Artists", hint: "Search artists\u2026" },
        { key: "track",  label: "Tracks",  hint: "Search track names\u2026" },
        { key: "year",   label: "Year",    hint: "Search release years\u2026" }
    ]
    function _filterInfo(key) {
        for (var i = 0; i < _searchFilters.length; i++)
            if (_searchFilters[i].key === key) return _searchFilters[i]
        return _searchFilters[0]
    }

    function openSearch() {
        if (_view === "album") goBack()
        _searchOpen = true
        omniSearchInput.forceActiveFocus()
    }
    function setSearchFilter(key) {
        _searchFilter = key
        library.setSearchFilter(key)
        library.searchLibrary(omniSearchInput.text)
        libGridView.contentY = 0
        libListView.contentY = 0
    }
    // ctrl+shift+f: open the search if needed, then toggle the filter menu.
    function toggleSearchFilterMenu() {
        if (!_searchOpen) openSearch()
        if (searchFilterMenu.visible) searchFilterMenu.visible = false
        else searchFilterMenu.open()
        omniSearchInput.forceActiveFocus()
    }
    function closeSearch() {
        searchFilterMenu.visible = false
        _searchOpen = false
        _searchQuery = ""
        omniSearchInput.text = ""
        library.searchLibrary("")
        omniSearchInput.focus = false
    }
    on_ViewChanged: if (_view !== "library" && _searchOpen) closeSearch()

    // navigation state for forward-to-album
    property string _prevBrowseDir: ""
    property string _prevBrowseAlbumName: ""
    property bool   _prevFileMode: false
    property bool   _prevShowingCdView: false
    property bool   _canGoForwardToAlbum: false

    // mouse back/forward navigation
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.BackButton | Qt.ForwardButton
        onPressed: function(mouse) {
            if (mouse.button === Qt.BackButton)    { goBack();    mouse.accepted = true }
            if (mouse.button === Qt.ForwardButton) { goForward(); mouse.accepted = true }
        }
    }

    function goBack() {
        if (_view === "album") {
            _prevFileMode = _fileMode; _prevBrowseDir = _browseDir; _prevBrowseAlbumName = _browseAlbumName
            _prevShowingCdView = _showingCdView
            _canGoForwardToAlbum = true
            _browseDir = ""; _browseAlbumName = ""
            _showingCdView = false
            _view = "library"
        } else {
            library.navigateBack()
        }
    }

    function goForward() {
        if (_view === "library" && _canGoForwardToAlbum) {
            _canGoForwardToAlbum = false
            _browseDir = _prevBrowseDir; _browseAlbumName = _prevBrowseAlbumName
            _fileMode = _prevFileMode; _showingCdView = _prevShowingCdView
            _view = "album"
            if (_browseDir !== "") library.browseAlbum(_browseDir)
        } else {
            library.navigateForward()
        }
    }

    function openAlbumDir(dir) {
        _canGoForwardToAlbum = false
        player.openDroppedPaths([dir])
        _view = "album"
    }

    // called from the track list delegate to start playing a browsed library album.
    // all window-property mutations live here so delegate scope issues are avoided.
    property bool   _suppressFileModeFlag: false
    property string _playingAlbumDir: ""   // album dir currently loaded in the player from library
    function playBrowsedTrack(idx) {
        if (_browseDir !== "") {
            var paths = _browseTracks.map(function(t){ return t.path })
            // the model swaps from the browse list to the player's list, which
            // rebuilds the view at the top; restore the scroll once it lands.
            trackList.holdScroll(paths[0] || "")
            _playingAlbumDir = _browseDir
            _browseDir = ""; _browseAlbumName = ""
            _suppressFileModeFlag = true
            player.openDroppedPaths(paths)
            _suppressFileModeFlag = false
            Qt.callLater(function() { player.loadTrack(idx); player.playPause() })
        } else {
            player.loadTrack(idx); player.playPause()
        }
    }

    // breadcrumbs computed relative to library search roots;
    // appends album name when viewing an album's track list
    property var _crumbs: {
        var p = library.current_path.toString()
        var base
        if (p === "Library" || p === "") {
            base = [{name:"Library", path:""}]
        } else {
            try {
                var sj = JSON.parse(library.settings_json.toString())
                var roots = sj.search_paths || []
                var pp = p.replace(/\\/g, "/")
                var bestRoot = ""
                for (var i = 0; i < roots.length; i++) {
                    var r = roots[i].replace(/\\/g, "/")
                    if ((pp.startsWith(r + "/") || pp === r) && r.length > bestRoot.length) bestRoot = r
                }
                var result = [{name:"Library", path:""}]
                if (bestRoot.length > 0) {
                    var rest = pp.substring(bestRoot.length).replace(/^\//, "")
                    if (rest.length > 0) {
                        var segs = rest.split("/").filter(function(s){ return s.length > 0 })
                        var accum = bestRoot
                        segs.forEach(function(seg){ accum = accum + "/" + seg; result.push({name:seg, path:accum}) })
                    }
                } else {
                    var segs2 = pp.split(/[\/\\]/).filter(function(s){ return s.length > 0 })
                    var accum2 = ""
                    segs2.forEach(function(seg){ accum2 = accum2 + "/" + seg; result.push({name:seg, path:accum2}) })
                }
                base = result
            } catch(e) { base = [{name:"Library", path:""}] }
        }
        if (_view === "album") {
            var aName = _browseDir !== "" ? _browseAlbumName : player.album_title.toString()
            // for drag-and-drop / file mode, insert an unclickable 'Files' segment
            // between library and the album name.
            if (_fileMode) {
                base = base.concat([{name: "Files", path: "__files__"}])
            }
            if (aName.length > 0) {
                return base.concat([{name: aName, path: "__album__"}])
            }
        }
        return base
    }

    // when pending_open_dir is set by the library controller
    Connections {
        target: library
        function onPending_open_dirChanged() {
            var d = library.pending_open_dir.toString()
            if (d.length > 0) { openAlbumDir(d); library.openAlbum("") }
        }
    }

    Connections {
        target: player
        function onIs_file_modeChanged() {
            if (player.is_file_mode && !window._suppressFileModeFlag) { _fileMode = true; _browseDir = ""; _browseAlbumName = ""; _view = "album" }
        }
    }

    // 100 ms position updates are only needed while audio is actually playing;
    // when paused/idle the tick just drains smtc commands, so 300 ms is plenty.
    Timer { interval: player.is_playing ? 100 : 300; repeat: true; running: true; onTriggered: player.updatePosition() }
    Timer { interval: player.total_tracks > 0 && !player.is_file_mode ? 1000 : 3000; repeat: true
            running: !player.is_loading
            onTriggered: { if (player.drive_list.length === 0) player.scanDrives(); else player.checkDrive() } }
    // fast polling only matters while a disc load or library scan is in flight.
    Timer { interval: player.is_loading || library.is_scanning ? 150 : 500
            repeat: true; running: true; onTriggered: { player.pollLoad(); library.pollScan() } }
    // lyric results only arrive while a fetch is in flight.
    Timer { interval: 300; repeat: true; running: player.lyrics_loading; onTriggered: player.pollLyrics() }
    // spectrum bars: ~60 fps while playing for a responsive read. paused/idle
    // the bars are gated to 0 in qml, so there's no need to keep sampling.
    Timer { interval: 16; repeat: true
            running: player.is_playing && player.total_tracks > 0 && window.visualizerOn
            onTriggered: player.updateVisualizer() }
    // files opened from explorer: our own arguments at startup, or ones a
    // second instance forwarded here. they start playing right away.
    Timer { interval: 250; repeat: true; running: true
            onTriggered: {
                if (!player.openPending()) return
                _canGoForwardToAlbum = false
                Qt.callLater(function() {
                    if (player.total_tracks > 0) { player.loadTrack(0); if (!player.is_playing) player.playPause() }
                })
            } }

    DropArea {
        anchors.fill: parent; keys: ["text/uri-list"]
        onDropped: {
            var urls = []
            for (var i = 0; i < drop.urls.length; i++) urls.push(drop.urls[i].toString())
            if (urls.length > 0) { player.openDroppedPaths(urls); drop.accept() }
        }
    }

    // keyboard shortcuts
    property real _volBeforeMute: 1.0
    function togglePlayPause() {
        if (player.total_tracks > 0 && player.current_track >= 0) player.playPause()
    }
    // mirrors the prev button: restart the track past 4s, otherwise skip back.
    function prevTrackOrRestart() {
        if (!(player.current_track > 0 || player.current_time > 4)) return
        if (player.current_time > 4) { player.seek(0) }
        else { var wp = player.is_playing; player.previousTrack(); if (wp) player.playPause() }
    }
    function nextTrackShortcut() {
        if (!(player.current_track >= 0 && player.current_track < player.total_tracks - 1)) return
        var wp = player.is_playing; player.nextTrack(); if (wp) player.playPause()
    }
    // relative seek clamped to the track bounds.
    function seekBy(secs) {
        if (player.total_tracks <= 0 || player.current_track < 0) return
        player.seek(Math.max(0, Math.min(player.total_time, player.current_time + secs)))
    }
    function volumeBy(delta) {
        var v = Math.max(0, Math.min(1, volSlider.value + delta))
        volSlider.value = v; player.setVolumeLevel(v)
    }
    function toggleMute() {
        if (volSlider.value > 0.001) { _volBeforeMute = volSlider.value; volSlider.value = 0; player.setVolumeLevel(0) }
        else { var v = _volBeforeMute > 0.001 ? _volBeforeMute : 1.0; volSlider.value = v; player.setVolumeLevel(v) }
    }

    // pixels travelled per wheel notch. flickable's built-in wheel step is a
    // fraction of this, which is what made the lists feel sluggish.
    property real _wheelStep: 130
    property int  _wheelDuration: 260
    // scrolls `view` by the wheel event, easing via `anim` so repeated notches
    // retarget one animation instead of fighting each other. retargeting off
    // anim.to (not contentY) is what lets a fast flick of the wheel accumulate.
    function wheelScroll(view, anim, ev) {
        // the top of a ListView is originY, not 0 -- it shifts as delegates are
        // created or the model changes. clamping against 0 is what allowed
        // scrolling past the top of the list.
        var minY = view.originY
        var maxY = minY + Math.max(0, view.contentHeight - view.height)
        if (maxY <= minY) return
        view.cancelFlick()
        var base = anim.running ? anim.to : view.contentY
        var dy = (ev.angleDelta.y / 120) * window._wheelStep
        anim.to = Math.max(minY, Math.min(maxY, base - dy))
        anim.restart()
    }

    // disabled while the first-run "where's your music" field has focus so
    // typing a path doesn't trigger playback/volume shortcuts.
    property bool _shortcutsEnabled: !musicDirInput.activeFocus && !omniSearchInput.activeFocus
    Shortcut { sequence: "Space";       enabled: window._shortcutsEnabled; onActivated: togglePlayPause() }
    // arrows seek; shift+arrows change track.
    Shortcut { sequence: "Left";        enabled: window._shortcutsEnabled; onActivated: seekBy(-5) }
    Shortcut { sequence: "Right";       enabled: window._shortcutsEnabled; onActivated: seekBy(5) }
    Shortcut { sequence: "Shift+Left";  enabled: window._shortcutsEnabled; onActivated: prevTrackOrRestart() }
    Shortcut { sequence: "Shift+Right"; enabled: window._shortcutsEnabled; onActivated: nextTrackShortcut() }
    Shortcut { sequence: "Up";          enabled: window._shortcutsEnabled; onActivated: volumeBy(0.05) }
    Shortcut { sequence: "Down";        enabled: window._shortcutsEnabled; onActivated: volumeBy(-0.05) }
    Shortcut { sequence: "M";           enabled: window._shortcutsEnabled; onActivated: toggleMute() }
    Shortcut { sequence: "Ctrl+Left";  onActivated: goBack() }
    Shortcut { sequence: "Ctrl+Right"; onActivated: goForward() }
    Shortcut { sequence: "Ctrl+,"; onActivated: settingsWindow.show() }
    Shortcut { sequence: "Ctrl+F"; onActivated: window.openSearch() }
    Shortcut { sequence: "Ctrl+Shift+F"; onActivated: window.toggleSearchFilterMenu() }

    property int _lyricsTrackIdx: player.current_track
    on_LyricsTrackIdxChanged: {
        Qt.callLater(function() {
            var title  = (player.track_titles[player.current_track] || "").trim()
            var rawArt = (player.track_artists[player.current_track] || "").trim()
            var artist = rawArt.length > 0 ? rawArt : (player.album_artist || "").trim()
            if (title.length > 0 && player.album_title !== "Unknown Album")
                player.fetchLyrics(title, artist, player.album_title, player.total_time)
        })
    }

    // ScrollText component
    component ScrollText: Item {
        id: stRoot
        implicitHeight: stLabel.implicitHeight
        clip: true
        onWidthChanged: _resetX()
        property string text: ""
        property color  textColor: clrText
        property real   pixelSize: 13
        property string fontFamily: uiFont
        property bool   bold: false
        property bool   centered: false
        readonly property bool scrolling: stLabel.implicitWidth > stRoot.width
        function _resetX() {
            stLabel.x = (stRoot.centered && !stRoot.scrolling)
                        ? Math.round((stRoot.width - stLabel.implicitWidth) / 2) : 0
        }
        Text {
            id: stLabel; text: stRoot.text; color: stRoot.textColor
            font.pixelSize: stRoot.pixelSize; font.family: stRoot.fontFamily; font.bold: stRoot.bold
            onImplicitWidthChanged: if (!stRoot.scrolling) stRoot._resetX()
            SequentialAnimation on x {
                loops: Animation.Infinite; running: stRoot.scrolling
                onRunningChanged: if (!running) stRoot._resetX()
                PauseAnimation  { duration: 2200 }
                NumberAnimation { to: -(stLabel.implicitWidth - stRoot.width + 8)
                                  duration: Math.max(500, (stLabel.implicitWidth - stRoot.width) * 32)
                                  easing.type: Easing.Linear }
                PauseAnimation  { duration: 1600 }
                NumberAnimation { to: 0; duration: 1100; easing.type: Easing.InOutQuart }
            }
        }
    }

    // WaveText: per-character colour sweep (the lyrics loading effect)
    component WaveText: Row {
        id: wtRoot
        property string text: ""
        property real   pixelSize: 11
        property bool   animating: true
        spacing: 0
        Repeater {
            model: wtRoot.text.length
            delegate: Text {
                text: wtRoot.text[index]
                font.pixelSize: wtRoot.pixelSize; font.family: uiFont
                color: clrText2
                SequentialAnimation on color {
                    loops: Animation.Infinite
                    running: wtRoot.animating && wtRoot.visible
                    PauseAnimation  { duration: index * 70 }
                    ColorAnimation  { to: clrText;  duration: 300; easing.type: Easing.InOutSine }
                    ColorAnimation  { to: clrText2; duration: 300; easing.type: Easing.InOutSine }
                    PauseAnimation  { duration: (wtRoot.text.length - 1 - index) * 70 }
                }
            }
        }
    }

    // true only after the player has been reading the disc for >= 1s straight,
    // so the periodic empty-drive poll doesn't flash a "Reading CD" state.
    property bool _cdLoading: false
    readonly property bool _cdLoadingRaw: player.is_loading && !player.is_file_mode
    on_CdLoadingRawChanged: {
        if (_cdLoadingRaw) cdLoadingDelay.restart()
        else { cdLoadingDelay.stop(); _cdLoading = false }
    }
    Timer { id: cdLoadingDelay; interval: 1000; onTriggered: window._cdLoading = true }
    // same 1s debounce for the library tile, which also tracks disc reads done
    // while local files play (the album view spinner must ignore those).
    property bool _cdTileLoading: false
    readonly property bool _cdTileLoadingRaw: _cdLoadingRaw || player.cd_scanning
    on_CdTileLoadingRawChanged: {
        if (_cdTileLoadingRaw) cdTileLoadingDelay.restart()
        else { cdTileLoadingDelay.stop(); _cdTileLoading = false }
    }
    Timer { id: cdTileLoadingDelay; interval: 1000; onTriggered: window._cdTileLoading = true }
    readonly property bool _cdLoaded:  player.total_tracks > 0 && !player.is_file_mode
    // "CD" badge label; shows the disc position within a multi-cd release
    // (from musicbrainz), e.g. "CD 2/3".
    readonly property string _cdBadgeLabel:
        _cdLoaded && player.cd_disc_count > 1 && player.cd_disc_number > 0
        ? "CD " + player.cd_disc_number + "/" + player.cd_disc_count : "CD"

    // the arc spinner used across the app (library scan, "Reading CD..."),
    // sized to its item: 26 px gives the usual 10 px radius
    component Spinner: Shape {
        id: spn
        property bool running: visible
        property real stroke: 2
        readonly property real c: Math.min(width, height) / 2
        RotationAnimator on rotation { from: 0; to: 360; duration: 800; loops: Animation.Infinite; running: spn.running }
        ShapePath {
            strokeColor: clrText2; strokeWidth: spn.stroke; fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: spn.c; centerY: spn.c; radiusX: spn.c - 3; radiusY: spn.c - 3; startAngle: -90; sweepAngle: 250 }
        }
    }

    // blurhash stand-in for a cover that is still decoding. painted at 32 px and
    // stretched by the gpu, and unloaded again once the real image is up.
    component CoverBlur: Item {
        id: cvb
        property string cover: ""
        property bool loading: true
        readonly property bool shown: cvbLoader.item !== null && cvbLoader.item.ready
        Loader {
            id: cvbLoader
            active: cvb.loading && cvb.cover !== ""
            sourceComponent: BlurhashItem {
                width: 32; height: 32; source: cvb.cover
                transform: Scale { xScale: cvb.width / 32; yScale: cvb.height / 32 }
            }
        }
    }

    // a cover that took a noticeable moment to decode fades in over its
    // placeholder instead of popping in; a quick (or cached) one just appears.
    component CoverImage: Image {
        id: cvi
        // non-square art is cropped to its square box, never stretched
        clip: true
        property real _loadStart: Date.now()
        // false until the image is up and any fade has finished
        readonly property bool settled: status === Image.Ready && !cviFade.running
        onStatusChanged: {
            if (status === Image.Loading) _loadStart = Date.now()
            else if (status === Image.Ready && Date.now() - _loadStart > 100) cviFade.restart()
        }
        NumberAnimation { id: cviFade; target: cvi; property: "opacity"; from: 0; to: 1; duration: 150 }
    }

    // settings building blocks
    // flat settings section: heading + content, closed off by a full-width
    // divider like the rest of the window's panes.
    component SettingsCard: Item {
        default property alias content: cardCol.data
        property string heading: ""
        property string caption: ""
        property bool divider: true
        Layout.fillWidth: true
        implicitHeight: cardCol.implicitHeight + 36
        ColumnLayout {
            id: cardCol
            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
            anchors.leftMargin: 20; anchors.rightMargin: 20; anchors.topMargin: 18; spacing: 12
            ColumnLayout {
                Layout.fillWidth: true; spacing: 3
                visible: heading.length > 0
                Text { text: heading; color: clrText2; font.pixelSize: 11; font.family: uiFont; font.bold: true }
                Text { visible: caption.length > 0; text: caption; color: clrMuted; font.pixelSize: 10
                    font.family: uiFont; Layout.fillWidth: true; wrapMode: Text.WordWrap }
            }
        }
        Rectangle { visible: divider; anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
            height: 1; color: clrBorder }
    }

    // sliding pill switch.
    component PillToggle: Item {
        id: tg
        property bool checked: false
        signal toggled()
        implicitWidth: 34; implicitHeight: 20
        Rectangle {
            anchors.fill: parent; radius: 3
            color: tg.checked ? clrAccent : clrSurf2
            border.color: tg.checked ? clrAccent : clrBorder; border.width: 1
            Behavior on color { ColorAnimation { duration: 140 } }
            Rectangle {
                width: 14; height: 14; radius: 2; y: 3
                x: tg.checked ? parent.width - 17 : 3
                color: tg.checked ? clrBg : clrText2
                Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 140 } }
            }
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: tg.toggled() }
    }

    // bordered icon + label button.
    component TextButton: Rectangle {
        id: btn
        property string label: ""
        property string icon: ""
        property bool danger: false
        signal clicked()
        implicitWidth: btnRow.implicitWidth + 20; implicitHeight: 26; radius: 3
        color: btnMa.containsMouse ? (danger ? "#3c1a1a" : clrSurf2) : "transparent"
        border.color: clrBorder; border.width: 1
        Behavior on color { ColorAnimation { duration: 100 } }
        Row {
            id: btnRow; anchors.centerIn: parent; spacing: 7
            MatIcon {
                anchors.verticalCenter: parent.verticalCenter; visible: btn.icon.length > 0
                name: btn.icon; size: 13
                color: btn.danger && btnMa.containsMouse ? "#d07070" : clrText2
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter; text: btn.label
                color: btn.danger && btnMa.containsMouse ? "#d07070" : clrText2
                font.pixelSize: 11; font.family: uiFont
            }
        }
        MouseArea { id: btnMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: btn.clicked() }
    }

    // resize handles
    readonly property bool _resizable: Qt.platform.os !== "osx" && window.visibility !== Window.Maximized
    Item {
        anchors.fill: parent; z: 100; visible: window._resizable
        MouseArea { width:6;height:6;anchors.top:parent.top;anchors.left:parent.left;cursorShape:Qt.SizeFDiagCursor;onPressed:window.startSystemResize(Qt.TopEdge|Qt.LeftEdge) }
        MouseArea { width:6;height:6;anchors.top:parent.top;anchors.right:parent.right;cursorShape:Qt.SizeBDiagCursor;onPressed:window.startSystemResize(Qt.TopEdge|Qt.RightEdge) }
        MouseArea { width:6;height:6;anchors.bottom:parent.bottom;anchors.left:parent.left;cursorShape:Qt.SizeBDiagCursor;onPressed:window.startSystemResize(Qt.BottomEdge|Qt.LeftEdge) }
        MouseArea { width:6;height:6;anchors.bottom:parent.bottom;anchors.right:parent.right;cursorShape:Qt.SizeFDiagCursor;onPressed:window.startSystemResize(Qt.BottomEdge|Qt.RightEdge) }
        MouseArea { height:6;anchors.top:parent.top;anchors.left:parent.left;anchors.right:parent.right;anchors.leftMargin:6;anchors.rightMargin:6;cursorShape:Qt.SizeVerCursor;onPressed:window.startSystemResize(Qt.TopEdge) }
        MouseArea { height:6;anchors.bottom:parent.bottom;anchors.left:parent.left;anchors.right:parent.right;anchors.leftMargin:6;anchors.rightMargin:6;cursorShape:Qt.SizeVerCursor;onPressed:window.startSystemResize(Qt.BottomEdge) }
        MouseArea { width:6;anchors.top:parent.top;anchors.bottom:parent.bottom;anchors.left:parent.left;anchors.topMargin:6;anchors.bottomMargin:6;cursorShape:Qt.SizeHorCursor;onPressed:window.startSystemResize(Qt.LeftEdge) }
        MouseArea { width:6;anchors.top:parent.top;anchors.bottom:parent.bottom;anchors.right:parent.right;anchors.topMargin:6;anchors.bottomMargin:6;cursorShape:Qt.SizeHorCursor;onPressed:window.startSystemResize(Qt.RightEdge) }
    }

    // settings window
    Window {
        id: settingsWindow
        title: "Settings \u2013 Kanae"
        width: 520; height: 600
        minimumWidth: 440; minimumHeight: 420
        color: "transparent"
        flags: Qt.FramelessWindowHint | Qt.Dialog | Qt.Window

        property var settingsObj: {
            try { return JSON.parse(library.settings_json.toString()) }
            catch(e) { return {search_paths:[],merged_folders:[],ignored_folders:[],pinned_paths:[],merge_all_folders:false} }
        }

        Rectangle {
            anchors.fill: parent; color: clrBg; radius: 6; clip: true

            // title bar
            Rectangle {
                id: swTitleBar
                anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                height: 30; color: "transparent"; z: 10; radius: 6
                // square off the bottom corners
                Rectangle { anchors.left:parent.left;anchors.right:parent.right;anchors.bottom:parent.bottom;height:parent.height/2;color:"transparent" }
                Rectangle { anchors.bottom:parent.bottom;anchors.left:parent.left;anchors.right:parent.right;height:1;color:clrBorder }

                // start the move once a drag is under way rather than on press: macos
                // only honours startSystemMove while it holds the matching mouse event,
                // which a press handed back unaccepted often misses on a trackpad.
                DragHandler {
                    target: null; acceptedButtons: Qt.LeftButton
                    onActiveChanged: if (active) settingsWindow.startSystemMove()
                }

                Text {
                    anchors.centerIn: parent
                    text: "Settings"; color: clrText2; font.pixelSize: 11; font.family: uiFont
                }

                // close button
                Rectangle {
                    width: 30; height: parent.height
                    anchors.right: parent.right; anchors.top: parent.top
                    color: swClsHov.containsMouse ? "#3c1a1a" : "transparent"
                    radius: 6
                    // square off the left + bottom-left corner
                    Rectangle { anchors.left:parent.left;anchors.top:parent.top;anchors.bottom:parent.bottom;width:parent.radius;color:parent.color }
                    Rectangle { anchors.left:parent.left;anchors.right:parent.right;anchors.bottom:parent.bottom;height:parent.radius;color:parent.color }
                    Behavior on color { ColorAnimation { duration: 100 } }
                    MatIcon {
                        anchors.centerIn: parent; name: "close"; size: 11
                        color: swClsHov.containsMouse ? "#d07070" : clrText2
                    }
                    MouseArea { id: swClsHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: settingsWindow.close() }
                }
            }

            Flickable {
                id: swFlick
                anchors.top: swTitleBar.bottom; anchors.topMargin: 0
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                contentHeight: swCol.implicitHeight; clip: true

                NumberAnimation{id:swWheelAnim;target:swFlick;property:"contentY";duration:window._wheelDuration;easing.type:Easing.OutCubic;onFinished:target.returnToBounds()}
                WheelHandler{acceptedDevices:PointerDevice.Mouse;onWheel:function(ev){window.wheelScroll(swFlick,swWheelAnim,ev)}}

                ScrollBar.vertical: ScrollBar {
                    policy: ScrollBar.AsNeeded
                    contentItem: Rectangle { implicitWidth:4;radius:2;color:clrMuted;opacity:parent.active?0.85:0.3 }
                    background: Rectangle { color:"transparent" }
                }

                ColumnLayout {
                    id: swCol
                    anchors.left: parent.left; anchors.right: parent.right
                    spacing: 0

                    // search paths
                    SettingsCard {
                        heading: "Search Paths"
                        caption: "Folders that Kanae scans for music"

                        Repeater {
                            model: settingsWindow.settingsObj.search_paths || []
                            Item {
                                Layout.fillWidth: true; implicitHeight: 30
                                Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                                    height: 1; color: clrBorder; opacity: 0.5 }
                                RowLayout {
                                    anchors.fill: parent; spacing: 8
                                    MatIcon { name: "folder"; size: 13; color: clrMuted }
                                    Text { Layout.fillWidth: true; text: modelData; color: clrText2
                                        font.pixelSize: 11; font.family: uiFont; elide: Text.ElideRight }
                                    Rectangle {
                                        width: 22; height: 22; radius: 3
                                        color: swRmHov.containsMouse ? "#3c1a1a" : "transparent"
                                        Behavior on color { ColorAnimation { duration: 100 } }
                                        MatIcon { anchors.centerIn: parent; name: "trash"; size: 13
                                            color: swRmHov.containsMouse ? "#d07070" : clrText2 }
                                        MouseArea { id: swRmHov; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            property string pv: modelData; onClicked: library.removeSearchPath(pv) }
                                    }
                                }
                            }
                        }

                        TextButton { label: "Add Folder"; icon: "folder-plus"; onClicked: library.openFolderPicker() }
                    }

                    // display
                    SettingsCard {
                        heading: "Display"
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Column {
                                Layout.fillWidth: true; spacing: 3
                                Text { text: "Merge all folders"; color: clrText; font.pixelSize: 12; font.family: uiFont }
                                Text { text: "Show only albums, hide folder tiles"; color: clrText2; font.pixelSize: 10; font.family: uiFont }
                            }
                            PillToggle {
                                checked: settingsWindow.settingsObj.merge_all_folders === true
                                onToggled: library.setMergeAll(!(settingsWindow.settingsObj.merge_all_folders === true))
                            }
                        }
                    }

                    // merged / ignored folders
                    SettingsCard {
                        heading: "Merged Folders"
                        visible: (settingsWindow.settingsObj.merged_folders || []).length > 0
                        Repeater {
                            model: settingsWindow.settingsObj.merged_folders || []
                            RowLayout {
                                Layout.fillWidth: true; spacing: 6
                                Text { Layout.fillWidth: true; text: modelData; color: clrText2; font.pixelSize: 11; font.family: uiFont; elide: Text.ElideRight }
                                TextButton { label: "Unmerge"; property string pv: modelData; onClicked: library.setFolderOption(pv, "merge_remove") }
                            }
                        }
                    }

                    SettingsCard {
                        heading: "Ignored Folders"
                        visible: (settingsWindow.settingsObj.ignored_folders || []).length > 0
                        Repeater {
                            model: settingsWindow.settingsObj.ignored_folders || []
                            RowLayout {
                                Layout.fillWidth: true; spacing: 6
                                Text { Layout.fillWidth: true; text: modelData; color: clrText2; font.pixelSize: 11; font.family: uiFont; elide: Text.ElideRight }
                                TextButton { label: "Show"; property string pv: modelData; onClicked: library.setFolderOption(pv, "ignore_remove") }
                            }
                        }
                    }

                    // lyrics
                    SettingsCard {
                        heading: "Lyrics"
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Column {
                                Layout.fillWidth: true; spacing: 3
                                Text { text: "Romanize Japanese lyrics"; color: clrText; font.pixelSize: 12; font.family: uiFont }
                                Text { text: "Convert kana and kanji to romaji"; color: clrText2; font.pixelSize: 10; font.family: uiFont }
                            }
                            PillToggle {
                                checked: settingsWindow.settingsObj.romanize_lyrics === true
                                onToggled: {
                                    library.setRomanizeLyrics(!(settingsWindow.settingsObj.romanize_lyrics === true))
                                    player.reapplyLyrics()
                                }
                            }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: clrBorder; opacity: 0.5 }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Column {
                                Layout.fillWidth: true; spacing: 3
                                Text { text: "Disable 100-entry limit"; color: clrText; font.pixelSize: 12; font.family: uiFont }
                                Text { text: "Keep all cached lyrics indefinitely"; color: clrText2; font.pixelSize: 10; font.family: uiFont }
                            }
                            PillToggle {
                                checked: settingsWindow.settingsObj.lrc_limit_disabled === true
                                onToggled: library.setLrcLimitDisabled(!(settingsWindow.settingsObj.lrc_limit_disabled === true))
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            TextButton { label: "Purge LRC cache"; icon: "refresh"; onClicked: library.purgeLrcCache() }
                            TextButton { label: "Purge no-lyrics cache"; icon: "refresh"; onClicked: library.purgeNoLyricsCache() }
                        }
                    }

                    // interface
                    SettingsCard {
                        heading: "Interface"
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Column {
                                Layout.fillWidth: true; spacing: 3
                                Text { text: "Spectrum visualizer"; color: clrText; font.pixelSize: 12; font.family: uiFont }
                                Text { text: "Show animated bars under the lyrics"; color: clrText2; font.pixelSize: 10; font.family: uiFont }
                            }
                            PillToggle {
                                checked: settingsWindow.settingsObj.visualizer !== false
                                onToggled: library.setVisualizer(!(settingsWindow.settingsObj.visualizer !== false))
                            }
                        }
                    }

                    // playback
                    SettingsCard {
                        heading: "Playback"
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Column {
                                Layout.fillWidth: true; spacing: 3
                                Text { text: "Crossfade"; color: clrText; font.pixelSize: 12; font.family: uiFont }
                                Text { text: "Overlap the end of a track with the next one"
                                    color: clrText2; font.pixelSize: 10; font.family: uiFont }
                            }
                            PillToggle {
                                checked: settingsWindow.settingsObj.crossfade === true
                                onToggled: {
                                    var v = !(settingsWindow.settingsObj.crossfade === true)
                                    library.setCrossfade(v)
                                    player.setCrossfadeConfig(v, window._crossfadeSecs)
                                }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            opacity: settingsWindow.settingsObj.crossfade === true ? 1.0 : 0.4
                            Behavior on opacity { NumberAnimation { duration: 130 } }
                            Text { text: "Duration"; color: clrText2; font.pixelSize: 11; font.family: uiFont }
                            Slider {
                                id: xfSlider
                                Layout.fillWidth: true
                                enabled: settingsWindow.settingsObj.crossfade === true
                                from: 1; to: 12; stepSize: 0.5
                                implicitHeight: 20; padding: 0
                                value: window._crossfadeSecs
                                onMoved: {
                                    library.setCrossfadeSecs(value)
                                    player.setCrossfadeConfig(settingsWindow.settingsObj.crossfade === true, value)
                                }
                                background: Item { implicitHeight: 20
                                    Rectangle { anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width; height: 3; radius: 1; color: clrSurf2
                                        Rectangle { width: parent.width * xfSlider.visualPosition; height: parent.height
                                            radius: 1; color: clrAccent } } }
                                handle: Rectangle {
                                    x: xfSlider.visualPosition * xfSlider.availableWidth - width / 2
                                    y: xfSlider.availableHeight / 2 - height / 2
                                    width: 11; height: 11; radius: 5.5
                                    color: xfSlider.pressed ? "#ffffff" : clrAccent }
                            }
                            Text { text: xfSlider.value.toFixed(1) + "s"; color: clrText
                                font.pixelSize: 11; font.family: monoFont
                                horizontalAlignment: Text.AlignRight
                                Layout.preferredWidth: 34 }
                        }
                    }

                    // integrations
                    SettingsCard {
                        heading: "Integrations"
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Column {
                                Layout.fillWidth: true; spacing: 3
                                Text { text: "Discord Rich Presence"; color: clrText; font.pixelSize: 12; font.family: uiFont }
                                Text { text: "Show what you're listening to on Discord"; color: clrText2; font.pixelSize: 10; font.family: uiFont }
                            }
                            PillToggle {
                                checked: settingsWindow.settingsObj.discord_rpc !== false
                                onToggled: {
                                    var v = !(settingsWindow.settingsObj.discord_rpc !== false)
                                    library.setDiscordRpc(v)
                                    player.setDiscordEnabled(v)
                                }
                            }
                        }
                    }

                    // library maintenance
                    SettingsCard {
                        heading: "Library"
                        TextButton { label: "Rescan Library"; icon: "refresh"; onClicked: library.startScan() }
                    }

                    // about
                    SettingsCard {
                        heading: "About"
                        divider: false
                        RowLayout {
                            Layout.fillWidth: true; spacing: 10
                            Image {
                                source: "qrc:/images/kanae.png"
                                Layout.preferredWidth: 32; Layout.preferredHeight: 32
                                sourceSize.width: 64; sourceSize.height: 64
                                fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true
                            }
                            Column {
                                Layout.fillWidth: true; spacing: 2
                                Text { text: "Kanae"; color: clrText; font.pixelSize: 12; font.family: uiFont; font.bold: true }
                                Text { text: "Version " + library.app_version; color: clrText2; font.pixelSize: 10; font.family: uiFont }
                            }
                            TextButton { label: "Source"; onClicked: Qt.openUrlExternally(library.app_repo) }
                            TextButton { label: "Releases"; onClicked: Qt.openUrlExternally(library.app_repo + "/releases") }
                        }
                    }

                    Item { implicitHeight: 6 }
                }
            }
        }
    }

    // root background
    Rectangle {
        id: rootBg
        anchors.fill: parent
        // a natively maximized window overhangs the screen by its (invisible) frame.
        anchors.margins: window.visibility === Window.Maximized
            ? Math.max(0, (window.width - Screen.width) / 2, (window.height - Screen.height) / 2) : 0
        color: clrBg; radius: window.visibility === Window.Maximized ? 0 : 6; clip: true

        // titlebar
        Rectangle {
            id: titleBar
            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
            height: 30; color: "transparent"; z: 10

            // start the move once a drag is under way rather than on press: macos
            // only honours startSystemMove while it holds the matching mouse event,
            // which a press handed back unaccepted often misses on a trackpad.
            DragHandler {
                target: null; acceptedButtons: Qt.LeftButton
                onActiveChanged: if (active) window.startSystemMove()
            }

            // macos traffic lights
            Item {
                id: trafficLights; visible: Qt.platform.os === "osx"
                anchors.left: parent.left; anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter; width: 52; height: 12
                HoverHandler { id: tlHover }
                Rectangle { x:0;width:12;height:12;radius:6;color:tlHover.hovered?"#FF5F57":"#606060"
                    Behavior on color{ColorAnimation{duration:120}}
                    MouseArea{anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onClicked:Qt.quit()} }
                Rectangle { x:20;width:12;height:12;radius:6;color:tlHover.hovered?"#FEBC2E":"#606060"
                    Behavior on color{ColorAnimation{duration:120}}
                    MouseArea{anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onClicked:window.showMinimized()} }
                Rectangle { x:40;width:12;height:12;radius:6;color:tlHover.hovered?"#28C840":"#606060"
                    Behavior on color{ColorAnimation{duration:120}}
                    MouseArea{anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor
                        onClicked: window.visibility===Window.FullScreen?window.showNormal():window.showFullScreen()} }
            }

            // macos settings button (right side of titlebar)
            Item {
                id: macSettingsBtn
                visible: Qt.platform.os === "osx"
                anchors.right: parent.right; anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                width: 22; height: 22

                Rectangle {
                    anchors.fill: parent; radius: 4
                    color: macSettingsHov.containsMouse ? clrSurf2 : "transparent"
                    border.color: macSettingsHov.containsMouse ? clrBorder : "transparent"
                    border.width: 1
                    Behavior on color { ColorAnimation { duration: 100 } }
                }
                MatIcon {
                    anchors.centerIn: parent; name: "settings"; size: 13
                    color: macSettingsHov.containsMouse ? clrText : clrText2
                }
                MouseArea { id: macSettingsHov; anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor; onClicked: settingsWindow.show() }
            }

            // now playing (left-aligned): > artist - title, title brightest.
            MatIcon {
                id: npTitleIcon
                visible: player.is_playing && player.total_tracks > 0
                anchors.left: Qt.platform.os === "osx" ? trafficLights.right : parent.left
                anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                name: "play"; size: 13; color: "#5a5a5a"
            }
            Text {
                anchors.left: npTitleIcon.right
                anchors.right: Qt.platform.os === "osx" ? macSettingsBtn.left : winButtons.left
                anchors.leftMargin: 6; anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                textFormat: Text.StyledText
                text: {
                    if (!player.is_playing || player.total_tracks === 0) return ""
                    function esc(s){ return s.replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;") }
                    var title  = esc((player.track_titles[player.current_track] || "").trim())
                    var rawArt = (player.track_artists[player.current_track] || "").trim()
                    var artist = esc(rawArt.length > 0 ? rawArt : (player.album_artist || "").trim())
                    var head = artist.length > 0
                        ? "<font color='#7a7a7a'>" + artist + "</font>&nbsp;&nbsp;<font color='#3a3a3a'>-</font>&nbsp;&nbsp;"
                        : ""
                    return head + "<font color='#a8a8a8'>" + title + "</font>"
                }
                font.pixelSize: 11; font.family: uiFont
            }

            // windows titlebar buttons
            Row {
                id: winButtons; visible: Qt.platform.os !== "osx"
                anchors.right: parent.right; anchors.top: parent.top; height: titleBar.height

                // settings button (cog icon)
                Rectangle {
                    width: 32; height: parent.height; color: "transparent"
                    Rectangle { anchors.fill:parent; color:settingsHov.containsMouse?clrSurf2:"transparent"; Behavior on color{ColorAnimation{duration:100}} }
                    MatIcon {
                        anchors.centerIn: parent; name: "settings"; size: 13
                        color: settingsHov.containsMouse ? clrText : clrText2
                    }
                    MouseArea { id:settingsHov; anchors.fill:parent; hoverEnabled:true
                        cursorShape:Qt.PointingHandCursor
                        onClicked: settingsWindow.show() }
                }
                Rectangle { width:1; height:parent.height; color:clrBorder }
                Rectangle {
                    width:32;height:parent.height;color:"transparent"
                    Rectangle{anchors.fill:parent;color:minHov.containsMouse?clrSurf2:"transparent";Behavior on color{ColorAnimation{duration:100}}}
                    MatIcon{anchors.centerIn:parent;name:"minimize";size:11;color:minHov.containsMouse?clrText:clrText2}
                    MouseArea{id:minHov;anchors.fill:parent;hoverEnabled:true;onClicked:window.showMinimized()}
                }
                Rectangle {
                    width:32;height:parent.height;color:"transparent"
                    Rectangle{anchors.fill:parent;color:maxHov.containsMouse?clrSurf2:"transparent";Behavior on color{ColorAnimation{duration:100}}}
                    // drawn empty square: the icon font is a FILL=1 subset, so the
                    // crop_square glyph renders as a solid block.
                    Rectangle{anchors.centerIn:parent;width:7;height:7
                        visible:window.visibility!==Window.Maximized
                        color:"transparent";border.width:1
                        border.color:maxHov.containsMouse?clrText:clrText2}
                    MatIcon{anchors.centerIn:parent;size:11;name:"restore"
                        visible:window.visibility===Window.Maximized
                        color:maxHov.containsMouse?clrText:clrText2}
                    MouseArea{id:maxHov;anchors.fill:parent;hoverEnabled:true;
                        onClicked:{if(Qt.platform.os==="windows")player.toggleMaximize();else if(window.visibility===Window.Maximized)window.showNormal();else window.showMaximized()}}
                }
                Rectangle {
                    width:32;height:parent.height;color:"transparent"
                    // oversized and clipped so only the top-right corner follows the window's rounding.
                    Item{anchors.fill:parent;clip:true
                        Rectangle{x:-radius;width:parent.width+radius;height:parent.height+radius;radius:rootBg.radius
                            color:clsHov.containsMouse?"#3c1a1a":"transparent";Behavior on color{ColorAnimation{duration:100}}}}
                    MatIcon{anchors.centerIn:parent;name:"close";size:11;color:clsHov.containsMouse?"#d07070":clrText2}
                    MouseArea{id:clsHov;anchors.fill:parent;hoverEnabled:true;onClicked:Qt.quit()}
                }
            }
            Rectangle { anchors.bottom:parent.bottom;anchors.left:parent.left;anchors.right:parent.right;height:1;color:clrBorder }
        }

        // content
        ColumnLayout {
            anchors.top: titleBar.bottom
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            spacing: 0

            // main SplitView (always visible: sidebar + right panel)
            SplitView {
                Layout.fillWidth: true; Layout.fillHeight: true
                orientation: Qt.Horizontal

                handle: Item {
                    id: splitHandle
                    implicitWidth: 1; implicitHeight: 1
                    // which pane this divider sizes. both side panes are capped
                    // below half the window, so the sidebar's divider is always in
                    // the left half and the queue's in the right. comparing with
                    // queuePane.x breaks: a hidden queue is never laid out (x 0),
                    // and an open one sits just right of its own divider.
                    readonly property bool forSidebar: parent && x + width / 2 < parent.width / 2
                    readonly property Item pane: forSidebar ? sidebarColumn : queuePane

                    Rectangle {
                        anchors.centerIn:parent;width:1;height:parent.height
                        color:splitGrab.pressed?clrAccent:splitGrab.containsMouse?clrMuted:clrBorder
                        Behavior on color{ColorAnimation{duration:100}}
                    }

                    // the divider is 1px, which is a miserable drag target, so the
                    // grab area overhangs it by 4px on each side. that means doing
                    // the resize here rather than letting SplitView drive it: the
                    // pane's own onWidthChanged still records the new share.
                    MouseArea {
                        id: splitGrab
                        anchors.fill: parent
                        anchors.leftMargin: -4; anchors.rightMargin: -4
                        hoverEnabled: true
                        cursorShape: Qt.SplitHCursor
                        property real startScene: 0
                        property real startW: 0
                        onPressed: function(mouse) {
                            startScene = mapToItem(null, mouse.x, 0).x
                            startW = splitHandle.pane.width
                        }
                        onPositionChanged: function(mouse) {
                            if (!pressed) return
                            var pane = splitHandle.pane
                            var dx = mapToItem(null, mouse.x, 0).x - startScene
                            var w = splitHandle.forSidebar ? startW + dx : startW - dx
                            pane.SplitView.preferredWidth = Math.round(Math.max(
                                pane.SplitView.minimumWidth,
                                Math.min(pane.SplitView.maximumWidth, w)))
                        }
                    }
                }

                // left sidebar (always visible)
                ColumnLayout {
                    id: sidebarColumn
                    property real _ratio: 200.0/880.0
                    SplitView.preferredWidth: Math.round(window.width * _ratio)
                    SplitView.minimumWidth: 200; SplitView.maximumWidth: Math.min(400, Math.round(window.width*0.45))
                    spacing: 0; clip: true
                    onWidthChanged: {
                        if(!window._resizing) {
                            var mxW=Math.min(400,Math.round(window.width*0.45))
                            _ratio=Math.max(200/window.width,Math.min(mxW/window.width,width/window.width))
                        }
                    }

                    readonly property real _naturalCoverH:
                        (coverImg.status===Image.Ready&&coverImg.implicitWidth>0)
                        ? sidebarColumn.width*coverImg.implicitHeight/coverImg.implicitWidth
                        : sidebarColumn.width
                    property real _curtainH: _naturalCoverH
                    property real _topSepH: 1
                    property real _slideX: -200
                    property real _coverTarget: _naturalCoverH
                    property bool _toTopPending: false
                    readonly property real _thumbW:
                        (coverImg.status===Image.Ready&&coverImg.implicitHeight>0)
                        ? Math.round(70*coverImg.implicitWidth/coverImg.implicitHeight) : 70
                    property real _thumbTarget: 70

                    Binding {
                        when:!window.coverOnSide&&!toSideAnim.running&&!toTopAnim.running&&!sidebarColumn._toTopPending
                        target:sidebarColumn;property:"_curtainH";value:sidebarColumn._naturalCoverH
                    }
                    SequentialAnimation {
                        id:toSideAnim
                        ScriptAction{script:{sidebarColumn._thumbTarget=sidebarColumn._thumbW;sidebarColumn._slideX=-(sidebarColumn._thumbTarget+4)}}
                        ParallelAnimation{
                            NumberAnimation{target:sidebarColumn;property:"_curtainH";to:0;duration:220;easing.type:Easing.OutCubic}
                            NumberAnimation{target:sidebarColumn;property:"_topSepH";to:0;duration:220;easing.type:Easing.OutCubic}
                            NumberAnimation{target:sidebarColumn;property:"_slideX";to:0;duration:220;easing.type:Easing.OutCubic}
                        }
                    }
                    SequentialAnimation {
                        id:toTopAnim
                        ScriptAction{script:{sidebarColumn._toTopPending=false;sidebarColumn._coverTarget=sidebarColumn._naturalCoverH;sidebarColumn._thumbTarget=sidebarColumn._thumbW;sidebarColumn._topSepH=1;sidebarColumn._curtainH=0}}
                        ParallelAnimation{
                            NumberAnimation{target:sidebarColumn;property:"_slideX";to:-(sidebarColumn._thumbTarget+4);duration:220;easing.type:Easing.OutCubic}
                            NumberAnimation{target:sidebarColumn;property:"_curtainH";to:sidebarColumn._coverTarget;duration:220;easing.type:Easing.OutCubic}
                        }
                    }
                    Connections{target:window;function onCoverOnSideChanged(){
                        if(window.coverOnSide){toTopAnim.stop();toSideAnim.restart()}
                        else{sidebarColumn._toTopPending=true;toSideAnim.stop();toTopAnim.restart()}
                    }}

                    Item {
                        id:coverTopItem;Layout.fillWidth:true;Layout.preferredHeight:sidebarColumn._curtainH;clip:true
                        Rectangle {
                            id:coverRect;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top
                            height:sidebarColumn._naturalCoverH;color:clrSurf2
                            border.color:coverImg.status!==Image.Ready&&!coverBlur.shown?clrBorder:"transparent";border.width:1
                            CoverBlur{id:coverBlur;anchors.fill:parent;cover:player.cover_art_path;loading:!coverImg.settled}
                            // cap the decode size: embedded art is often 1500-3000 px and a
                            // full-res rgba texture of that costs tens of mb. 1024 covers the
                            // sidebar's 400 px max width even on 2x-dpi screens.
                            CoverImage{id:coverImg;anchors.fill:parent;source:player.cover_art_path;fillMode:Image.PreserveAspectCrop;smooth:true;mipmap:true;visible:status===Image.Ready
                                asynchronous:true;sourceSize.width:1024;sourceSize.height:1024}
                            Canvas{anchors.centerIn:parent;width:44;height:44;opacity:0.3;visible:coverImg.status!==Image.Ready&&!coverBlur.shown
                                onPaint:{var c=getContext("2d");c.clearRect(0,0,44,44);c.beginPath();c.arc(22,22,20,0,2*Math.PI);c.strokeStyle="#888";c.lineWidth=1.5;c.stroke();c.beginPath();c.arc(22,22,4,0,2*Math.PI);c.fillStyle="#666";c.fill()}}
                            MouseArea{anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:coverOnSide=true}
                        }
                    }
                    // only meaningful while there is a cover above it; collapsed it would
                    // sit directly under the title bar's own border and read as one thick line
                    Rectangle{Layout.fillWidth:true;color:clrBorder
                        height:sidebarColumn._curtainH>0?sidebarColumn._topSepH:0}
                    Item{id:metaBlock;Layout.fillWidth:true;Layout.preferredHeight:70;clip:true
                        Rectangle{id:thumbRect;x:sidebarColumn._slideX;y:0;height:70;width:sidebarColumn._thumbW;color:clrSurf2
                            // collapsed the thumb is flush with the title bar line above and
                            // the sidebar separator below, so only the right edge gets a line
                            border.color:coverImg.status!==Image.Ready&&!thumbBlur.shown?clrBorder:"transparent"
                            border.width:window.coverOnSide?0:1;clip:true
                            CoverBlur{id:thumbBlur;anchors.fill:parent;cover:player.cover_art_path;loading:!thumbImg.settled}
                            Rectangle{anchors.right:parent.right;anchors.top:parent.top;anchors.bottom:parent.bottom
                                width:1;color:clrBorder;visible:window.coverOnSide&&coverImg.status!==Image.Ready&&!thumbBlur.shown}
                            // same source + sourceSize as coverImg so both share one cache entry.
                            CoverImage{id:thumbImg;anchors.fill:parent;source:player.cover_art_path;fillMode:Image.PreserveAspectCrop;smooth:true;mipmap:true;visible:coverImg.status===Image.Ready
                                asynchronous:true;sourceSize.width:1024;sourceSize.height:1024}
                            MouseArea{anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:coverOnSide=false}}
                        Column{
                            anchors.left:parent.left;anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter
                            anchors.leftMargin:Math.max(12,sidebarColumn._slideX+sidebarColumn._thumbW+10);anchors.rightMargin:10;spacing:3
                            ScrollText{width:parent.width;text:player.album_title;textColor:clrText;pixelSize:12;bold:true}
                            ScrollText{width:parent.width;text:player.album_artist;textColor:clrText2;pixelSize:11}
                            ScrollText{width:parent.width;visible:player.album_year.length>0;text:player.album_year;textColor:"#3a3a3a";pixelSize:10}
                        }
                    }
                    Rectangle{Layout.fillWidth:true;height:1;color:clrBorder}

                    // lyrics
                    Item {
                        id:lyricsArea;Layout.fillWidth:true;Layout.fillHeight:true;clip:true
                        property var timesArr:{var a=[];for(var i=0;i<player.lyric_times.length;i++)a.push(parseFloat(player.lyric_times[i]));return a}
                        property int activeIdx:{if(!player.lyrics_synced)return -1;var t=player.current_time;var times=timesArr;var best=-1;for(var i=0;i<times.length;i++){if(times[i]<=t+0.05)best=i;else break};return best}
                        // per-line extras: word timings ([] for line-synced lines) and voice overlaps
                        property var metaObj:{if(player.lyric_meta.length===0)return {};try{return JSON.parse(player.lyric_meta)}catch(e){return {}}}
                        property var wordsArr:metaObj.words||[]
                        // two voices: a line stays current until held[i] while a later one is sung over it
                        property var heldArr:metaObj.held||[]
                        property var secondArr:metaObj.second||[]
                        function hasWords(idx){return idx>=0&&idx<wordsArr.length&&wordsArr[idx].length>0}
                        function isActive(idx){if(idx<0||activeIdx<0||idx>activeIdx)return false;if(idx===activeIdx)return true
                            var h=heldArr[idx];return h!==undefined&&h!==null&&player.current_time<h}
                        function isSecondVoice(idx){return secondArr[idx]===true}
                        // a held line can still be filling in behind the latest one
                        function wipeNeeded(){for(var i=activeIdx;i>=0&&i>=activeIdx-3;i--){if(isActive(i)&&hasWords(i))return true};return breakLen(activeIdx)>0}
                        // an empty line lasting at least this long is an instrumental break with a
                        // progress bar; mirrors lrclib::BREAK_MIN_SECS
                        readonly property real breakMinSecs:6
                        function breakLen(idx){if(!player.lyrics_synced||idx<0||idx+1>=timesArr.length||player.lyric_lines[idx].trim().length>0)return 0;var d=timesArr[idx+1]-timesArr[idx];return d>=breakMinSecs?d:0}
                        function escHtml(s){return s.replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;")}
                        function mixColor(a,b,f){return Qt.rgba(a.r+(b.r-a.r)*f,a.g+(b.g-a.g)*f,a.b+(b.b-a.b)*f,1).toString()}
                        // sung words take the row colour `on`, upcoming ones stay dim, and the word
                        // being sung fills in character by character with a two character soft edge
                        function wordHtml(idx,t,on){var w=wordsArr[idx];var out="",dim="";var flush=function(){if(dim.length){out+='<font color="'+clrText2+'">'+escHtml(dim)+'</font>';dim=""}}
                            for(var i=0;i<w.length;i++){var s=w[i][0],e=w[i][1],txt=w[i][2]
                                if(t>=e){flush();out+=escHtml(txt)}
                                else if(t<s){dim+=txt}
                                else{flush();var ch=Array.from(txt);var head=(t-s)/Math.max(e-s,0.001)*(ch.length+2)
                                    for(var k=0;k<ch.length;k++){var f=Math.max(0,Math.min(1,(head-k)/2));out+=f>=1?escHtml(ch[k]):'<font color="'+mixColor(clrText2,on,f)+'">'+escHtml(ch[k])+'</font>'}}}
                            flush();return out}
                        // player.current_time only moves every ~100 ms, so word-synced lines run their
                        // own clock in between, gently pulled toward each new position update
                        property real smoothTime:0;property real _baseT:0;property double _baseMs:0
                        property real _ct:player.current_time
                        on_CtChanged:{var now=Date.now();var d=_ct-(_baseT+(now-_baseMs)/1000)
                            _baseT=(player.is_playing&&Math.abs(d)<0.3)?_ct-d*0.75:_ct;_baseMs=now
                            if(!wipeClock.running)smoothTime=_ct}
                        Timer{id:wipeClock;interval:16;repeat:true;running:player.is_playing&&lyricsArea.visible&&lyricsArea.wipeNeeded()
                            onRunningChanged:{if(!running)lyricsArea.smoothTime=lyricsArea._ct}
                            onTriggered:{var a=lyricsArea;var t=Math.min(a._baseT+(Date.now()-a._baseMs)/1000,a._ct+0.25)
                                // never step backwards on jitter, only on a real seek
                                if(t>a.smoothTime||a.smoothTime-t>0.3)a.smoothTime=t}}
                        property bool userScrolled:false;property bool _autoScrolling:false
                        Timer{id:resyncGuardTimer;interval:800;repeat:false;onTriggered:lyricsArea._autoScrolling=false}
                        function syncScroll(idx){if(idx<0||lyricsView.count===0)return;lyricsWheelAnim.stop();lyricsArea._autoScrolling=true;lyricsView.positionViewAtIndex(idx,ListView.Center);resyncGuardTimer.restart()}
                        property var _lyricsWatch:player.lyric_lines
                        on_LyricsWatchChanged:{lyricsArea.userScrolled=false;syncScroll(lyricsArea.activeIdx)}
                        onActiveIdxChanged:{if(!userScrolled)syncScroll(activeIdx)}
                        ListView{id:lyricsView;anchors.fill:parent;clip:true;model:player.lyric_lines;spacing:0;flickDeceleration:600;maximumFlickVelocity:6000
                            // only the auto-follow glides; wheel scrolling drives
                            // contentY through lyricsWheelAnim instead, so it is
                            // not dragged out to 700 ms per notch.
                            Behavior on contentY{enabled:lyricsArea._autoScrolling;NumberAnimation{duration:700;easing.type:Easing.InOutQuart}}
                            NumberAnimation{id:lyricsWheelAnim;target:lyricsView;property:"contentY";duration:window._wheelDuration;easing.type:Easing.OutCubic;onFinished:target.returnToBounds()}
                            // setting contentY directly emits no movement signals,
                            // so the resync badge has to be armed here.
                            WheelHandler{acceptedDevices:PointerDevice.Mouse
                                onWheel:function(ev){lyricsArea.userScrolled=true;window.wheelScroll(lyricsView,lyricsWheelAnim,ev)}}
                            ScrollBar.vertical:ScrollBar{policy:ScrollBar.AlwaysOff}
                            onMovementStarted:{if(!lyricsArea._autoScrolling)lyricsArea.userScrolled=true}
                            header:Item{width:lyricsView.width;height:Math.max(0,lyricsView.height/2-24)}
                            footer:Item{width:lyricsView.width;height:Math.max(0,lyricsView.height/2)}
                            delegate:MouseArea{id:lyricRow;width:lyricsView.width;height:lyricRowText.implicitHeight+16;hoverEnabled:true;preventStealing:false
                                onClicked:{var times=lyricsArea.timesArr;if(player.lyrics_synced&&index<times.length){player.seek(times[index]);lyricsArea.userScrolled=false;lyricsArea.syncScroll(index)}}
                                Text{id:lyricRowText;anchors.centerIn:parent;width:parent.width-24
                                    property bool current:lyricsArea.isActive(index)
                                    property bool wordSync:current&&lyricsArea.hasWords(index)
                                    textFormat:wordSync?Text.StyledText:Text.PlainText
                                    text:wordSync?lyricsArea.wordHtml(index,lyricsArea.smoothTime,color):modelData
                                    // plain lyrics have no current line, so every row reads at full strength
                                    color:{if(current||!player.lyrics_synced)return lyricRow.containsMouse?clrAccent:clrText;return lyricRow.containsMouse?clrText:clrText2}
                                    // a second voice sung over another line reads as a different singer
                                    font.pixelSize:current?12:11;font.bold:current;font.italic:lyricsArea.isSecondVoice(index);font.family:uiFont
                                    wrapMode:Text.WordWrap;horizontalAlignment:Text.AlignHCenter
                                    Behavior on color{ColorAnimation{duration:150}}
                                    Behavior on font.pixelSize{NumberAnimation{duration:150}}
                                }
                                // instrumental break: a short bar filling up over the break's length
                                Rectangle{id:breakBar;anchors.centerIn:parent;width:48;height:3;radius:1.5
                                    property real len:lyricsArea.breakLen(index)
                                    property bool current:index===lyricsArea.activeIdx
                                    visible:len>0;color:clrBorder
                                    opacity:current?1:0.5;Behavior on opacity{NumberAnimation{duration:300}}
                                    Rectangle{height:parent.height;radius:parent.radius;color:breakBar.current?clrText:clrText2
                                        width:{if(index<lyricsArea.activeIdx)return parent.width;if(!breakBar.current||breakBar.len<=0)return 0
                                            return parent.width*Math.max(0,Math.min(1,(lyricsArea.smoothTime-lyricsArea.timesArr[index])/breakBar.len))}}
                                }
                            }
                        }
                        Rectangle{anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;height:40;z:1
                            gradient:Gradient{
                                GradientStop{position:0;color:clrBg}
                                GradientStop{position:1;color:"transparent"}
                            }}
                        Rectangle{anchors.left:parent.left;anchors.right:parent.right;anchors.bottom:parent.bottom;height:40;z:1
                            gradient:Gradient{
                                GradientStop{position:0;color:"transparent"}
                                GradientStop{position:1;color:clrBg}
                            }}
                        Rectangle{visible:lyricsArea.userScrolled&&player.lyric_lines.length>0;anchors.bottom:parent.bottom;anchors.left:parent.left;anchors.margins:8
                            width:resyncLabel.implicitWidth+16;height:20;radius:3;color:clrSurf2;border.color:clrBorder;border.width:1;z:2
                            Text{id:resyncLabel;anchors.centerIn:parent;text:"\u21A9 resync";color:clrText2;font.pixelSize:10;font.family:uiFont}
                            MouseArea{anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:{lyricsArea.userScrolled=false;lyricsArea.syncScroll(lyricsArea.activeIdx)}}
                        }

                        // loading / empty overlay
                        Item {
                            anchors.centerIn: parent; z: 3
                            visible: player.lyrics_loading || (!player.lyrics_loading && player.lyric_lines.length === 0 && player.total_tracks > 0)
                            width: parent.width; height: 40

                            Text {
                                id: noLyricsText
                                anchors.centerIn: parent
                                text: player.lyrics_instrumental ? "Instrumental" : "No lyrics found."
                                font.pixelSize: 11; font.family: uiFont
                                visible: !player.lyrics_loading
                                color: clrText2
                            }

                            WaveText {
                                anchors.centerIn: parent
                                visible: player.lyrics_loading
                                animating: player.lyrics_loading
                                text: "Loading lyrics..."
                            }
                        }
                    }

                    // spectrum visualizer
                    // sits at the bottom of the sidebar, just under the lyrics.
                    // bars read player.vis_bands (0..1 strings) refreshed at
                    // ~60 fps by vizTimer; is_playing gates each bar to 0 so
                    // they fall away smoothly on pause.
                    Rectangle{Layout.fillWidth:true;Layout.preferredHeight:(player.is_playing&&window.visualizerOn)?1:0;color:clrBorder;visible:Layout.preferredHeight>0
                        Behavior on Layout.preferredHeight{NumberAnimation{duration:180;easing.type:Easing.OutCubic}}}
                    Item {
                        id: vizArea
                        Layout.fillWidth: true
                        Layout.preferredHeight: (player.is_playing && window.visualizerOn) ? 34 : 0
                        visible: Layout.preferredHeight > 0
                        clip: true
                        Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                        // bars keep a roughly constant width, so a wider sidebar
                        // gets more of them rather than fatter ones. rust clamps
                        // the count to 8..64; mirror that here so the Repeater
                        // never asks for bands the backend won't produce.
                        readonly property real _gap: 3
                        readonly property real _barTarget: 5
                        readonly property int n: Math.max(8, Math.min(64,
                            Math.floor((width - 24 + _gap) / (_barTarget + _gap))))
                        readonly property real _barW: Math.max(2, (width - 24 - (n - 1) * _gap) / n)
                        property var bands: player.vis_bands

                        // tell the backend how many bands to compute.
                        onNChanged: player.vis_band_count = n
                        Component.onCompleted: player.vis_band_count = n
                        Row {
                            anchors.centerIn: parent
                            height: 24
                            spacing: vizArea._gap
                            Repeater {
                                model: vizArea.n
                                delegate: Item {
                                    width: vizArea._barW; height: 24
                                    required property int index
                                    readonly property real v: {
                                        var b = vizArea.bands
                                        return (player.is_playing && index < b.length) ? parseFloat(b[index]) : 0
                                    }
                                    Rectangle {
                                        anchors.bottom: parent.bottom
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: parent.width; radius: 1
                                        height: 2 + parent.v * 22
                                        color: clrText2
                                        opacity: 0.3 + parent.v * 0.6
                                        // rust already emits smooth 60fps gravity motion; this only
                                        // de-steps between property updates, so keep it to ~1 frame.
                                        Behavior on height { NumberAnimation { duration: 20; easing.type: Easing.Linear } }
                                    }
                                }
                            }
                        }
                    }
                }

                // right panel
                Item {
                    SplitView.fillWidth: true; SplitView.minimumWidth: 220

                    // path bar (always visible)
                    Rectangle {
                        id: rightPathBar
                        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                        height: 34; color: clrSurface
                        Rectangle { anchors.bottom:parent.bottom;anchors.left:parent.left;anchors.right:parent.right;height:1;color:clrBorder }

                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 4

                            // back
                            Rectangle {
                                width:22;height:22;radius:3
                                color: backPathHov.containsMouse && (library.can_go_back || _view === "album") ? clrSurf2 : "transparent"
                                opacity: library.can_go_back || _view === "album" ? 1 : 0.3
                                Behavior on color { ColorAnimation { duration: 80 } }
                                MatIcon { anchors.centerIn:parent; name:"chevron-left"; size:11
                                    color: backPathHov.containsMouse ? clrText : clrText2 }
                                MouseArea { id:backPathHov;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor
                                    onClicked: if(library.can_go_back || window._view === "album") window.goBack() }
                            }

                            // forward
                            Rectangle {
                                width:22;height:22;radius:3
                                color: fwdPathHov.containsMouse && (library.can_go_forward || (_view === "library" && _canGoForwardToAlbum)) ? clrSurf2 : "transparent"
                                opacity: library.can_go_forward || (_view === "library" && _canGoForwardToAlbum) ? 1 : 0.3
                                Behavior on color { ColorAnimation { duration: 80 } }
                                MatIcon { anchors.centerIn:parent; name:"chevron-right"; size:11
                                    color: fwdPathHov.containsMouse ? clrText : clrText2 }
                                MouseArea { id:fwdPathHov;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor
                                    onClicked: if(library.can_go_forward || (window._view === "library" && window._canGoForwardToAlbum)) window.goForward() }
                            }

                            // breadcrumbs (relative to library root)
                            Row {
                                id: crumbsRow
                                Layout.fillWidth: true; spacing: 0; clip: true

                                function navigateCrumb(itemPath) {
                                    if (itemPath === "__album__" || itemPath === "__files__") return
                                    window._canGoForwardToAlbum = false
                                    window._browseDir = ""; window._browseAlbumName = ""; window._fileMode = false; window._showingCdView = false
                                    window._view = "library"
                                    if (itemPath === "") library.navigateToRoot()
                                    else library.navigateTo(itemPath)
                                }

                                Repeater {
                                    model: window._crumbs
                                    delegate: Item {
                                        id: crumbDelegate
                                        required property var modelData
                                        required property int index
                                        property bool crumbIsLast: window._view === "library"
                                            ? crumbDelegate.index === window._crumbs.length - 1
                                            : (crumbDelegate.modelData.path === "__album__" || crumbDelegate.modelData.path === "__files__")
                                        height: 34
                                        width: crumbInner.implicitWidth

                                        Row {
                                            id: crumbInner
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 0

                                            // chevron separator (not before first item)
                                            Item {
                                                visible: crumbDelegate.index > 0
                                                width: 18; height: 11
                                                anchors.verticalCenter: parent.verticalCenter
                                                MatIcon { anchors.centerIn: parent; name: "chevron-right"; size: 11; color: clrMuted }
                                            }

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: crumbDelegate.modelData.name
                                                font.pixelSize: 12; font.family: uiFont
                                                color: crumbDelegate.crumbIsLast ? clrText
                                                     : crumbMa.containsMouse       ? clrAccent
                                                     : clrText2
                                                Behavior on color { ColorAnimation { duration: 80 } }
                                            }
                                        }

                                        MouseArea {
                                            id: crumbMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            enabled: !crumbDelegate.crumbIsLast
                                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: crumbsRow.navigateCrumb(crumbDelegate.modelData.path)
                                        }
                                    }
                                }
                            }

                            // eject (visible when viewing the audio cd)
                            Rectangle {
                                width: 22; height: 22; radius: 3
                                visible: player.drive_list.length > 0 && (_view === "library" || (_view === "album" && _showingCdView))
                                color: pathEjectHov.containsMouse ? clrSurf2 : "transparent"
                                Behavior on color { ColorAnimation { duration: 80 } }
                                MatIcon { anchors.centerIn: parent; name: "eject"; size: 12
                                    color: pathEjectHov.containsMouse ? clrText : clrText2 }
                                MouseArea { id: pathEjectHov; anchors.fill: parent; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor; onClicked: player.ejectDisc() }
                            }

                            // grid/list toggle (only relevant in library view)
                            Row {
                                spacing: 4; visible: _view === "library"
                                // album sort mode (click to cycle). persisted via
                                // library.setAlbumSort -> settings.json; _cur re-reads it.
                                Rectangle {
                                    id: sortToggle
                                    width: sortRow.implicitWidth + 16; height: 22; radius: 3
                                    color: sortHov.containsMouse ? clrSurf2 : "transparent"
                                    Behavior on color { ColorAnimation { duration: 80 } }
                                    readonly property var _modes: ["artist", "artist_desc", "album", "album_desc",
                                                                   "year_desc", "year_asc"]
                                    readonly property var _labels: ({"artist": "Artist", "artist_desc": "Artist",
                                                                     "album": "Album", "album_desc": "Album",
                                                                     "year_desc": "Year", "year_asc": "Year"})
                                    readonly property bool _desc: _cur.slice(-5) === "_desc"
                                    property string _cur: {
                                        try {
                                            var s = JSON.parse(library.settings_json)
                                            return s.album_sort && _modes.indexOf(s.album_sort) >= 0 ? s.album_sort : "artist"
                                        } catch (e) { return "artist" }
                                    }
                                    Row {
                                        id: sortRow; anchors.centerIn: parent; spacing: 4
                                        // direction arrow: chevron glyph rotated up (ascending: a-z,
                                        // oldest first) or down (descending: z-a, newest first),
                                        // flipping with a short spin.
                                        MatIcon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            name: "chevron-right"; size: 11
                                            rotation: sortToggle._desc ? 90 : -90
                                            Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                            color: sortHov.containsMouse ? clrText : clrText2
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: sortToggle._labels[sortToggle._cur]
                                            color: sortHov.containsMouse ? clrText : clrText2
                                            font.pixelSize: 10; font.family: uiFont
                                        }
                                    }
                                    MouseArea {
                                        id: sortHov; anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            var i = sortToggle._modes.indexOf(sortToggle._cur)
                                            library.setAlbumSort(sortToggle._modes[(i + 1) % sortToggle._modes.length])
                                        }
                                    }
                                }
                                Rectangle {
                                    width:22;height:22;radius:3
                                    color: gridToggleHov.containsMouse || window._libUseGrid ? clrSurf2 : "transparent"
                                    Behavior on color { ColorAnimation { duration: 80 } }
                                    MatIcon { anchors.centerIn:parent; name:"grid"; size:11; color:window._libUseGrid?clrText:clrText2 }
                                    MouseArea{id:gridToggleHov;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onClicked:window._libUseGrid=true}
                                }
                                Rectangle {
                                    width:22;height:22;radius:3
                                    color: listToggleHov.containsMouse || !window._libUseGrid ? clrSurf2 : "transparent"
                                    Behavior on color { ColorAnimation { duration: 80 } }
                                    MatIcon { anchors.centerIn:parent; name:"list"; size:11; color:!window._libUseGrid?clrText:clrText2 }
                                    MouseArea{id:listToggleHov;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onClicked:window._libUseGrid=false}
                                }
                            }

                            // search (far right) - collapsed state of the field below
                            Rectangle {
                                width:22;height:22;radius:3
                                opacity: window._searchOpen ? 0 : 1
                                color: searchToggleHov.containsMouse ? clrSurf2 : "transparent"
                                Behavior on color { ColorAnimation { duration: 80 } }
                                Behavior on opacity { NumberAnimation { duration: 90 } }
                                MatIcon { anchors.centerIn:parent; name:"search"; size:12
                                    color: searchToggleHov.containsMouse ? clrText : clrText2 }
                                MouseArea{id:searchToggleHov;anchors.fill:parent;hoverEnabled:true
                                    cursorShape:Qt.PointingHandCursor;onClicked:window.openSearch()}
                            }
                        }

                        // search field - grows out of the button to cover the whole bar
                        Rectangle {
                            id: omniSearch
                            anchors.right: parent.right; anchors.top: parent.top
                            height: parent.height - 1
                            width: window._searchOpen ? parent.width : 32
                            visible: window._searchOpen || width > 33
                            color: clrSurface
                            clip: true
                            // opening is the move the user is waiting on, so it is
                            // quick and front-loaded; closing gets out of the way
                            // faster still.
                            Behavior on width {
                                NumberAnimation {
                                    duration: window._searchOpen ? 170 : 130
                                    easing.type: window._searchOpen ? Easing.OutQuint : Easing.OutCubic
                                }
                            }

                            // swallows clicks meant for the field, which would
                            // otherwise reach the path-bar buttons underneath.
                            MouseArea {
                                anchors.fill: parent
                                enabled: window._searchOpen
                                cursorShape: Qt.IBeamCursor
                                onClicked: omniSearchInput.forceActiveFocus()
                            }

                            MatIcon {
                                id: omniSearchIcon
                                anchors.left: parent.left; anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                name: "search"; size: 12; color: clrText2
                            }

                            TextInput {
                                id: omniSearchInput
                                anchors.left: omniSearchIcon.right; anchors.leftMargin: 8
                                anchors.right: omniSearchFilter.left; anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                height: 20; clip: true
                                color: clrText; font.pixelSize: 12; font.family: uiFont
                                verticalAlignment: TextInput.AlignVCenter
                                selectByMouse: true
                                selectionColor: clrSurf2; selectedTextColor: clrText
                                opacity: window._searchOpen ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 90 } }
                                // results come straight back from the in-memory
                                // index, so every keystroke can query directly.
                                onTextChanged: {
                                    window._searchQuery = text
                                    library.searchLibrary(text)
                                    libGridView.contentY = 0
                                    libListView.contentY = 0
                                }
                                // while the filter menu is up the arrows and enter
                                // drive it, so focus can stay in the field.
                                Keys.onPressed: function(ev) {
                                    if (!searchFilterMenu.visible) return
                                    if (ev.key === Qt.Key_Down || ev.key === Qt.Key_Up) {
                                        searchFilterMenu.move(ev.key === Qt.Key_Down ? 1 : -1)
                                        ev.accepted = true
                                    } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                                        searchFilterMenu.pick(searchFilterMenu.highlighted)
                                        ev.accepted = true
                                    }
                                }
                                Keys.onEscapePressed: {
                                    if (searchFilterMenu.visible) searchFilterMenu.visible = false
                                    else window.closeSearch()
                                }

                                Text {
                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                    visible: omniSearchInput.text.length === 0
                                    text: window._filterInfo(window._searchFilter).hint
                                    color: clrText2; font.pixelSize: 12; font.family: uiFont; opacity: 0.6
                                }
                            }

                            // filter toggle; shows the active filter's name when it
                            // narrows the search, so a stale filter is never hidden.
                            Rectangle {
                                id: omniSearchFilter
                                readonly property bool active: window._searchFilter !== "all"
                                anchors.right: omniSearchClear.left; anchors.rightMargin: 4
                                anchors.verticalCenter: parent.verticalCenter
                                height: 22; radius: 3
                                width: active ? filterRow.implicitWidth + 12 : 22
                                opacity: window._searchOpen ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 90 } }
                                color: omniFilterHov.containsMouse || searchFilterMenu.visible || active ? clrSurf2 : "transparent"
                                Behavior on color { ColorAnimation { duration: 80 } }
                                Row {
                                    id: filterRow
                                    anchors.centerIn: parent; spacing: 4
                                    MatIcon { anchors.verticalCenter: parent.verticalCenter; name: "filter"; size: 12
                                        color: omniFilterHov.containsMouse || searchFilterMenu.visible || omniSearchFilter.active ? clrText : clrText2 }
                                    Text {
                                        visible: omniSearchFilter.active
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: window._filterInfo(window._searchFilter).label
                                        color: clrText; font.pixelSize: 10; font.family: uiFont
                                    }
                                }
                                MouseArea { id: omniFilterHov; anchors.fill: parent; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor; onClicked: window.toggleSearchFilterMenu() }
                            }

                            Rectangle {
                                id: omniSearchClear
                                anchors.right: parent.right; anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                width: 22; height: 22; radius: 3
                                opacity: window._searchOpen ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 90 } }
                                color: omniClearHov.containsMouse ? clrSurf2 : "transparent"
                                Behavior on color { ColorAnimation { duration: 80 } }
                                MatIcon { anchors.centerIn: parent; name: "close"; size: 12
                                    color: omniClearHov.containsMouse ? clrText : clrText2 }
                                MouseArea { id: omniClearHov; anchors.fill: parent; hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor; onClicked: window.closeSearch() }
                            }
                        }
                    }

                    // library browser (visible when _view === "library")
                    ColumnLayout {
                        anchors.top: rightPathBar.bottom
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        spacing: 0
                        visible: _view === "library"

                        // library grid / list
                        Item {
                            id: libBrowserArea
                            Layout.fillWidth: true; Layout.fillHeight: true

                            // empty state
                            Column {
                                anchors.centerIn: parent; spacing: 12
                                visible: !library.is_scanning && libBrowserArea.nodes.length === 0

                                Canvas {
                                    width:48;height:48;anchors.horizontalCenter:parent.horizontalCenter;opacity:0.4
                                    onPaint:{ var c=getContext("2d");c.clearRect(0,0,48,48)
                                        c.beginPath();c.arc(24,24,21,0,2*Math.PI);c.strokeStyle="#555";c.lineWidth=1.5;c.stroke()
                                        c.beginPath();c.arc(24,24,4,0,2*Math.PI);c.fillStyle="#555";c.fill() }
                                }
                                Text { anchors.horizontalCenter:parent.horizontalCenter
                                    text: window._searchActive ? "No matches" : "No music found"
                                    color:clrText2;font.pixelSize:13;font.family:uiFont }
                                Row {
                                    visible: !window._searchActive
                                    anchors.horizontalCenter:parent.horizontalCenter;spacing:8
                                    Rectangle {
                                        width:addFolderLbl.implicitWidth+20;height:26;radius:3
                                        color:addFolHov.containsMouse?clrSurf2:"transparent"
                                        border.color:clrBorder;border.width:1
                                        Behavior on color{ColorAnimation{duration:100}}
                                        Text{id:addFolderLbl;anchors.centerIn:parent;text:"Add Folder";color:clrText2;font.pixelSize:11;font.family:uiFont}
                                        MouseArea{id:addFolHov;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onClicked:library.openFolderPicker()}
                                    }
                                }
                            }

                            // scanning spinner
                            Column {
                                anchors.centerIn: parent; spacing: 10
                                visible: library.is_scanning && libBrowserArea.nodes.length === 0
                                Shape {
                                    anchors.horizontalCenter:parent.horizontalCenter;width:26;height:26
                                    RotationAnimator on rotation { from:0;to:360;duration:800;loops:Animation.Infinite;running:library.is_scanning }
                                    ShapePath { strokeColor:clrText2;strokeWidth:2;fillColor:"transparent";capStyle:ShapePath.RoundCap
                                        PathAngleArc{centerX:13;centerY:13;radiusX:10;radiusY:10;startAngle:-90;sweepAngle:250} }
                                }
                                Text { anchors.horizontalCenter:parent.horizontalCenter;text:library.scan_message;color:clrText2;font.pixelSize:11;font.family:uiFont }
                            }

                            property bool useGrid: window._libUseGrid
                            property var nodes: {
                                if (window._searchActive) {
                                    try { return JSON.parse(library.search_results) } catch(e) { return [] }
                                }
                                try {
                                    var base = JSON.parse(library.library_nodes)
                                    var atRoot = library.current_path.toString() === "Library" || library.current_path.toString() === ""
                                    // only an audio cd (or a drive still being read) gets a tile;
                                    // the cd_* properties describe the disc even in file mode.
                                    var cdLoading = window._cdTileLoading
                                    if (atRoot && player.drive_list.length > 0 && (player.cd_present || cdLoading)) {
                                        var cdNode = {
                                            kind: "cd", path: "__cd__", id: "__cd__",
                                            name: player.cd_title || "Audio CD",
                                            album_artist: cdLoading ? "" : player.cd_artist,
                                            year: cdLoading ? "" : player.cd_year,
                                            cover_url: cdLoading ? "" : player.cd_cover,
                                            pinned: false,
                                            loading: cdLoading
                                        }
                                        return [cdNode].concat(base)
                                    }
                                    return base
                                } catch(e) { return [] }
                            }

                            // grid view - flush tiles, 0 padding
                            GridView {
                                id: libGridView
                                anchors.fill: parent
                                visible: parent.useGrid && parent.nodes.length > 0
                                clip: true
                                property int numCols: Math.max(1, Math.floor(width / 150))
                                cellWidth: Math.floor(width / numCols)
                                cellHeight: cellWidth + 60
                                model: parent.nodes

                                NumberAnimation{id:libGridWheelAnim;target:libGridView;property:"contentY";duration:window._wheelDuration;easing.type:Easing.OutCubic;onFinished:target.returnToBounds()}
                                WheelHandler{acceptedDevices:PointerDevice.Mouse;onWheel:function(ev){window.wheelScroll(libGridView,libGridWheelAnim,ev)}}

                                ScrollBar.vertical: ScrollBar {
                                    policy: ScrollBar.AsNeeded
                                    contentItem: Rectangle { implicitWidth:4;radius:2;color:clrMuted;opacity:parent.active?0.85:0.3 }
                                    background: Rectangle { color:"transparent" }
                                }

                                delegate: Item {
                                    width: libGridView.cellWidth; height: libGridView.cellHeight
                                    required property var modelData
                                    required property int index

                                    // hover tint
                                    Rectangle {
                                        anchors.fill: parent
                                        color: gridItemHov.containsMouse ? "#18ffffff" : "transparent"
                                        Behavior on color { ColorAnimation { duration: 100 } }
                                    }

                                    // tile borders
                                    // the last column's line would sit against the split handle
                                    Rectangle { anchors.right:parent.right; width:1; height:parent.height; color:clrBorder; z:1
                                        visible: (index + 1) % libGridView.numCols !== 0 }
                                    Rectangle { anchors.bottom:parent.bottom; height:1; width:parent.width; color:clrBorder; z:1 }

                                    // cover art (square)
                                    Rectangle {
                                        id: tileArt
                                        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                                        height: parent.width; color: clrSurf2
                                        CoverBlur {
                                            anchors.fill: parent; cover: modelData.cover_url || ""
                                            loading: !tileImg.settled && modelData.loading !== true
                                        }
                                        CoverImage {
                                            id: tileImg
                                            // no mipmap: at 320 px the texture is already ~1:1 with the
                                            // tile (cells are 150-300 px), so mipmaps would only add vram.
                                            anchors.fill: parent; fillMode: Image.PreserveAspectCrop; smooth: true
                                            source: modelData.cover_url || ""; visible: status === Image.Ready && modelData.loading !== true
                                            // decode off the ui thread at thumbnail size - full-size
                                            // covers otherwise cost several mb of texture per tile.
                                            asynchronous: true
                                            sourceSize.width: 320; sourceSize.height: 320
                                        }
                                        Canvas {
                                            anchors.centerIn: parent; width:40;height:40;opacity:0.35
                                            visible: (modelData.kind === "folder" || modelData.cover_url === "") && modelData.loading !== true
                                            onPaint: {
                                                var c=getContext("2d");c.clearRect(0,0,40,40)
                                                if(modelData.kind==="folder"){
                                                    c.fillStyle="#555";c.beginPath();c.moveTo(0,8);c.lineTo(14,8);c.lineTo(18,3);c.lineTo(40,3);c.lineTo(40,32);c.lineTo(0,32);c.closePath();c.fill()
                                                    c.fillStyle=clrBg;c.fillRect(3,10,34,20)
                                                } else {
                                                    c.beginPath();c.arc(20,20,16,0,2*Math.PI);c.strokeStyle="#666";c.lineWidth=2;c.stroke()
                                                    c.beginPath();c.arc(20,20,4,0,2*Math.PI);c.fillStyle="#444";c.fill()
                                                }
                                            }
                                            property string kk: modelData.kind; onKkChanged: requestPaint()
                                        }
                                        Spinner {
                                            anchors.centerIn: parent; width: 26; height: 26
                                            visible: modelData.loading === true
                                        }
                                    }

                                    // cd badge - marks the audio-cd tile apart from library albums
                                    Rectangle {
                                        visible: modelData.kind === "cd"
                                        anchors.left: tileArt.left; anchors.bottom: tileArt.bottom; anchors.margins: 6
                                        width: cdBadgeRow.implicitWidth + 12; height: 18; radius: 3
                                        color: "#cc161616"; border.color: clrBorder; border.width: 1
                                        Row {
                                            id: cdBadgeRow; anchors.centerIn: parent; spacing: 4
                                            MatIcon { anchors.verticalCenter: parent.verticalCenter; name: "album"; size: 11; color: clrAccent }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: window._cdBadgeLabel
                                                color: clrAccent; font.pixelSize: 9; font.bold: true; font.family: uiFont
                                            }
                                        }
                                    }

                                    // text area
                                    Column {
                                        anchors.top: tileArt.bottom; anchors.left: parent.left; anchors.right: parent.right
                                        anchors.bottom: parent.bottom; anchors.topMargin: 6
                                        anchors.leftMargin: 7; anchors.rightMargin: 7; spacing: 2
                                        WaveText { visible: modelData.loading === true; animating: visible; text: "Reading CD..."; pixelSize: 11 }
                                        Text { width:parent.width;visible:modelData.loading!==true;text:modelData.name;color:clrText;font.pixelSize:11;font.family:uiFont;elide:Text.ElideRight;wrapMode:Text.NoWrap }
                                        Text { width:parent.width;text:modelData.album_artist.length>0?modelData.album_artist:(modelData.year.length>0?modelData.year:"");color:clrText2;font.pixelSize:10;font.family:uiFont;elide:Text.ElideRight }
                                        Text { width:parent.width;visible:modelData.album_artist.length>0&&modelData.year.length>0;text:modelData.year;color:clrMuted;font.pixelSize:9;font.family:uiFont }
                                    }

                                    // pin dot
                                    Rectangle { visible:modelData.pinned;width:5;height:5;radius:2.5;color:clrAccent;anchors.top:parent.top;anchors.right:parent.right;anchors.margins:5 }

                                    MouseArea {
                                        id: gridItemHov; anchors.fill: parent; hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: function(mouse) {
                                            if (mouse.button === Qt.RightButton) {
                                                if (modelData.kind !== "cd") {
                                                    var mp = gridItemHov.mapToItem(rootBg, mouse.x, mouse.y)
                                                    itemCtxMenu.openAt(modelData.path, modelData.kind, mp.x, mp.y, modelData.id)
                                                }
                                                return
                                            }
                                            if (modelData.kind === "cd") { if (player.is_file_mode) player.loadDisc(); window._canGoForwardToAlbum = false; window._showingCdView = true; window._browseDir = ""; window._browseAlbumName = ""; window._fileMode = false; window._view = "album" }
                                            else if (modelData.kind === "folder") library.navigateTo(modelData.path)
                                            else {
                                                window._canGoForwardToAlbum = false; window._showingCdView = false; window._fileMode = false
                                                if (modelData.id === window._playingAlbumDir && player.is_file_mode) {
                                                    window._browseDir = ""; window._browseAlbumName = modelData.name; window._view = "album"
                                                    Qt.callLater(function() { if (player.current_track >= 0 && trackList.count > player.current_track) trackList.positionViewAtIndex(player.current_track, ListView.Center) })
                                                } else { library.browseAlbum(modelData.id); window._browseDir = modelData.id; window._browseAlbumName = modelData.name; window._view = "album" }
                                            }
                                        }
                                        onPressAndHold: {
                                            if (modelData.kind !== "cd") {
                                                var mp = gridItemHov.mapToItem(rootBg, gridItemHov.mouseX, gridItemHov.mouseY)
                                                itemCtxMenu.openAt(modelData.path, modelData.kind, mp.x, mp.y, modelData.id)
                                            }
                                        }
                                    }
                                }
                            }

                            // list view
                            ListView {
                                id: libListView
                                anchors.fill: parent
                                visible: !parent.useGrid && parent.nodes.length > 0
                                clip: true; spacing: 0
                                model: parent.nodes
                                NumberAnimation{id:libListWheelAnim;target:libListView;property:"contentY";duration:window._wheelDuration;easing.type:Easing.OutCubic;onFinished:target.returnToBounds()}
                                WheelHandler{acceptedDevices:PointerDevice.Mouse;onWheel:function(ev){window.wheelScroll(libListView,libListWheelAnim,ev)}}
                                ScrollBar.vertical: ScrollBar {
                                    policy: ScrollBar.AsNeeded
                                    contentItem: Rectangle { implicitWidth:4;radius:2;color:clrMuted;opacity:parent.active?0.85:0.3 }
                                    background: Rectangle { color:"transparent" }
                                }
                                delegate: Rectangle {
                                    width: libListView.width; height: 44
                                    required property var modelData
                                    color: listItemHov.containsMouse ? "#141414" : "transparent"
                                    Behavior on color { ColorAnimation { duration: 100 } }
                                    Rectangle { anchors.bottom:parent.bottom;anchors.left:parent.left;anchors.right:parent.right;height:1;color:clrBorder;opacity:0.5 }
                                    RowLayout {
                                        anchors.fill:parent;anchors.leftMargin:12;anchors.rightMargin:12;spacing:10
                                        Rectangle {
                                            width:32;height:32;radius:3;color:clrSurf2;clip:true
                                            CoverBlur{anchors.fill:parent;cover:modelData.cover_url||"";loading:!rowImg.settled&&modelData.loading!==true}
                                            CoverImage{id:rowImg;anchors.fill:parent;fillMode:Image.PreserveAspectCrop;smooth:true;mipmap:true;source:modelData.cover_url||"";visible:status===Image.Ready
                                                asynchronous:true;sourceSize.width:64;sourceSize.height:64}
                                            Spinner{anchors.centerIn:parent;width:16;height:16;stroke:1.5;visible:modelData.loading===true}
                                            Canvas{anchors.centerIn:parent;width:16;height:16;opacity:0.6;visible:(modelData.kind==="folder"||modelData.cover_url==="")&&modelData.loading!==true
                                                onPaint:{var c=getContext("2d");c.clearRect(0,0,16,16);if(modelData.kind==="folder"){c.fillStyle="#555";c.fillRect(0,3,16,11)}else{c.beginPath();c.arc(8,8,6,0,2*Math.PI);c.strokeStyle="#555";c.lineWidth=1.5;c.stroke()}}
                                                property string kk:modelData.kind;onKkChanged:requestPaint()}
                                        }
                                        Column{Layout.fillWidth:true;spacing:1
                                            WaveText{visible:modelData.loading===true;animating:visible;text:"Reading CD...";pixelSize:12}
                                            Text{width:parent.width;visible:modelData.loading!==true;text:modelData.name;color:clrText;font.pixelSize:12;font.family:uiFont;elide:Text.ElideRight}
                                            Text{width:parent.width;visible:modelData.album_artist.length>0;text:modelData.album_artist;color:clrText2;font.pixelSize:10;font.family:uiFont;elide:Text.ElideRight}
                                        }
                                        // cd badge - marks the audio-cd row apart from library albums
                                        Rectangle{
                                            visible: modelData.kind === "cd"
                                            width: listCdBadgeRow.implicitWidth + 12; height: 18; radius: 3
                                            color: "transparent"; border.color: clrBorder; border.width: 1
                                            Row {
                                                id: listCdBadgeRow; anchors.centerIn: parent; spacing: 4
                                                MatIcon { anchors.verticalCenter: parent.verticalCenter; name: "album"; size: 11; color: clrAccent }
                                                Text {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: window._cdBadgeLabel
                                                    color: clrAccent; font.pixelSize: 9; font.bold: true; font.family: uiFont
                                                }
                                            }
                                        }
                                        Text{text:modelData.year;color:clrText2;font.pixelSize:11;font.family:uiFont;visible:modelData.year.length>0}
                                        Rectangle{width:6;height:6;radius:3;color:clrAccent;visible:modelData.pinned}
                                    }
                                    MouseArea {
                                        id:listItemHov;anchors.fill:parent;hoverEnabled:true
                                        acceptedButtons:Qt.LeftButton|Qt.RightButton;cursorShape:Qt.PointingHandCursor
                                        onClicked: function(mouse) {
                                            if(mouse.button===Qt.RightButton){
                                                if(modelData.kind!=="cd"){var mp=listItemHov.mapToItem(rootBg,mouse.x,mouse.y);itemCtxMenu.openAt(modelData.path,modelData.kind,mp.x,mp.y,modelData.id)}
                                                return
                                            }
                                            if(modelData.kind==="cd"){if(player.is_file_mode)player.loadDisc();window._canGoForwardToAlbum=false;window._showingCdView=true;window._browseDir="";window._browseAlbumName="";window._fileMode=false;window._view="album"}
                                            else if(modelData.kind==="folder") library.navigateTo(modelData.path)
                                            else {
                                                window._canGoForwardToAlbum=false; window._showingCdView=false; window._fileMode=false
                                                if (modelData.id === window._playingAlbumDir && player.is_file_mode) {
                                                    window._browseDir=""; window._browseAlbumName=modelData.name; window._view="album"
                                                    Qt.callLater(function() { if (player.current_track >= 0 && trackList.count > player.current_track) trackList.positionViewAtIndex(player.current_track, ListView.Center) })
                                                } else { library.browseAlbum(modelData.id); window._browseDir = modelData.id; window._browseAlbumName = modelData.name; window._view = "album" }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // track list (visible when _view === "album")
                    Item {
                        anchors.top: rightPathBar.bottom
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        visible: _view === "album"

                        Item{anchors.fill:parent;visible:window._cdLoading&&_browseDir==="";z:5
                            Shape{anchors.centerIn:parent;width:26;height:26
                                RotationAnimator on rotation{from:0;to:360;duration:800;loops:Animation.Infinite;running:window._cdLoading}
                                ShapePath{strokeColor:clrText2;strokeWidth:2;fillColor:"transparent";capStyle:ShapePath.RoundCap
                                    PathAngleArc{centerX:13;centerY:13;radiusX:10;radiusY:10;startAngle:-90;sweepAngle:250}}}
                            WaveText{anchors.horizontalCenter:parent.horizontalCenter;anchors.top:parent.verticalCenter;anchors.topMargin:24
                                visible:parent.visible;animating:visible
                                text:"Reading CD...";pixelSize:12}
                        }

                        Item{anchors.fill:parent;visible:!window._cdLoading&&_browseDir===""&&(player.total_tracks===0||(_showingCdView&&player.is_file_mode))
                            Column{anchors.centerIn:parent;spacing:12
                                Canvas{width:48;height:48;anchors.horizontalCenter:parent.horizontalCenter;opacity:0.45;onPaint:{var c=getContext("2d");c.clearRect(0,0,48,48);c.beginPath();c.arc(24,24,21,0,2*Math.PI);c.strokeStyle="#555";c.lineWidth=1.5;c.stroke();c.beginPath();c.arc(24,24,4,0,2*Math.PI);c.fillStyle="#3a3a3a";c.fill()}}
                                Text{anchors.horizontalCenter:parent.horizontalCenter;text:player.drive_status.length>0?player.drive_status:"No disc inserted";color:clrText2;font.pixelSize:13;font.family:uiFont}
                            }
                        }

                        ListView{id:trackList;anchors.fill:parent;visible:(_browseDir!==""?_browseTracks.length>0:!player.is_loading&&player.total_tracks>0&&!(_showingCdView&&player.is_file_mode));clip:true;spacing:0
                            boundsBehavior:Flickable.StopAtBounds;flickDeceleration:600;maximumFlickVelocity:6000;model:_effectiveTracklist
                            // scroll offset to put back once the model holds the list
                            // starting with _holdFirstPath; -1 when nothing is held.
                            property real _holdY: -1
                            property string _holdFirstPath: ""
                            function holdScroll(firstPath) {
                                trackWheelAnim.stop()
                                _holdY = contentY - originY
                                _holdFirstPath = firstPath
                            }
                            function _restoreScroll() {
                                if (_holdY < 0 || !visible) return
                                var m = window._effectiveTracklist
                                if (_browseDir !== "" || m.length === 0 || (m[0].path || "") !== _holdFirstPath) return
                                var y = _holdY
                                _holdY = -1
                                forceLayout()
                                contentY = originY + Math.max(0, Math.min(y, contentHeight - height))
                            }
                            Connections{target:window;function on_EffectiveTracklistChanged(){Qt.callLater(trackList._restoreScroll)}}
                            // hidden while the player loads, so the size is only right once shown.
                            onVisibleChanged: if (visible) Qt.callLater(_restoreScroll)
                            add:Transition{NumberAnimation{property:"opacity";from:0;to:1;duration:180}}
                            delegate:Rectangle{
                                readonly property bool isCurrent:_browseDir===""&&index===player.current_track
                                width:trackList.width;height:42
                                color:isCurrent?clrSurf2:rowMs.containsMouse?"#141414":"transparent"
                                Behavior on color{ColorAnimation{duration:110}}
                                Rectangle{visible:isCurrent;width:2;height:18;anchors.left:parent.left;anchors.verticalCenter:parent.verticalCenter;color:clrAccent}
                                Rectangle{anchors.bottom:parent.bottom;anchors.left:parent.left;anchors.right:parent.right;height:1;color:clrBorder;opacity:0.5}
                                RowLayout{anchors.fill:parent;anchors.leftMargin:14;anchors.rightMargin:14;spacing:10
                                    Text{Layout.preferredWidth:22;text:(index+1).toString().padStart(2,"0");color:isCurrent?clrAccent:"#3a3a3a";font.pixelSize:11;font.bold:true;font.family:uiFont;Behavior on color{ColorAnimation{duration:110}}}
                                    Column{Layout.fillWidth:true;spacing:1
                                        ScrollText{width:parent.width;text:modelData.title;textColor:isCurrent?clrText:clrText2;pixelSize:13}
                                        Text{width:parent.width;visible:modelData.artist!=="";text:modelData.artist;color:isCurrent?"#888":"#3a3a3a";font.pixelSize:10;font.family:uiFont;elide:Text.ElideRight}
                                    }
                                    Text{text:modelData.duration;color:isCurrent?"#888":"#3a3a3a";font.pixelSize:11;font.family:monoFont;Behavior on color{ColorAnimation{duration:110}}}
                                }
                                MouseArea{id:rowMs;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor
                                    acceptedButtons:Qt.LeftButton|Qt.RightButton
                                    onClicked:function(mouse){
                                        if(mouse.button===Qt.RightButton){
                                            // cd tracks have no path, so nothing to queue.
                                            var p=modelData.path||""
                                            if(p!==""){var mp=rowMs.mapToItem(rootBg,mouse.x,mouse.y);itemCtxMenu.openAt(p,"track",mp.x,mp.y,"")}
                                            return
                                        }
                                        window.playBrowsedTrack(index)
                                    }}
                            }
                            NumberAnimation{id:trackWheelAnim;target:trackList;property:"contentY";duration:window._wheelDuration;easing.type:Easing.OutCubic;onFinished:target.returnToBounds()}
                            WheelHandler{acceptedDevices:PointerDevice.Mouse;onWheel:function(ev){window.wheelScroll(trackList,trackWheelAnim,ev)}}
                            ScrollBar.vertical:ScrollBar{id:vScrollBar;policy:ScrollBar.AsNeeded
                                contentItem:Rectangle{implicitWidth:4;radius:2;color:clrMuted;visible:vScrollBar.size<1.0;opacity:vScrollBar.active?0.85:0.3;Behavior on opacity{NumberAnimation{duration:200}}}
                                background:Rectangle{color:"transparent"}}
                        }
                    }
                }

                // queue pane (far right, toggled from under the seek bar)
                // rows are dragged vertically to reorder; the drop index is the
                // row the delegate's centre has travelled to, and the reorder is
                // applied in rust so the tui sees the same list.
                Item {
                    id: queuePane
                    // sized as a share of the window like the left sidebar, so it
                    // tracks window resizes; dragging the handle rewrites the share.
                    property real _ratio: 240.0/880.0
                    readonly property real openMinW: 180
                    readonly property real openMaxW: Math.min(420, Math.round(window.width*0.45))
                    readonly property real openW:
                        Math.max(openMinW, Math.min(openMaxW, Math.round(window.width*_ratio)))

                    // the slide animates how *open* the pane is, not how wide it
                    // is. animating the width instead would tie the slide to
                    // openW, so a handle drag would crawl to its new size over
                    // the slide duration -- and the animation would be skipped
                    // outright whenever the width binding happened to re-evaluate
                    // before a guard flag could be raised.
                    property real openFrac: window.queueOpen ? 1 : 0
                    Behavior on openFrac { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                    readonly property real paneW: openW * openFrac
                    visible: paneW > 1

                    // the handle is live only once the pane has finished sliding.
                    readonly property bool _live: window.queueOpen && openFrac > 0.999
                    Connections { target: window; function onQueueOpenChanged() {
                        // a previous handle drag will have overwritten preferredWidth
                        // with a plain value; rebind so the slide animation drives it.
                        queuePane.SplitView.preferredWidth = Qt.binding(function(){ return queuePane.paneW })
                    }}

                    // pinned while sliding (min == max makes the handle inert),
                    // released to the real bounds once open.
                    SplitView.preferredWidth: paneW
                    SplitView.minimumWidth: _live ? openMinW : paneW
                    SplitView.maximumWidth: _live ? openMaxW : paneW
                    clip: true

                    // handle drags land here as width changes. record the new share,
                    // then rebind preferredWidth once the drag settles so the pane
                    // goes back to following the window.
                    Timer { id: queueDragEnd; interval: 60; onTriggered:
                        queuePane.SplitView.preferredWidth = Qt.binding(function(){ return queuePane.paneW }) }
                    onWidthChanged: {
                        if (!_live || window._resizing) return
                        var r = Math.max(openMinW/window.width,
                                         Math.min(openMaxW/window.width, width/window.width))
                        if (Math.abs(r - _ratio) < 0.0005) return
                        _ratio = r
                        queueDragEnd.restart()
                    }

                    readonly property var rows: {
                        try { return JSON.parse(player.queue_json.toString()) } catch (e) { return [] }
                    }
                    readonly property int rowH: 44

                    // fixed-width content pinned to the pane's right edge. the pane's
                    // own width animates, so laying the content out against it would
                    // reflow every frame of the slide and visibly squash the wrapped
                    // "queue is empty" text. holding the content at its open width and
                    // letting the pane clip turns the same animation into a clean slide.
                    ColumnLayout {
                        id: queueContent
                        width: queuePane.openW
                        height: parent.height
                        x: parent.width - queuePane.openW
                        spacing: 0

                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 34
                            color: clrSurface
                            Rectangle { anchors.bottom:parent.bottom; anchors.left:parent.left; anchors.right:parent.right; height:1; color:clrBorder }
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 6
                                MatIcon { name: "queue"; size: 12; color: clrText2 }
                                Text { text: "Queue"; color: clrText; font.pixelSize: 11; font.bold: true; font.family: uiFont }
                                Text { text: player.queue_len > 0 ? player.queue_len.toString() : ""
                                    color: clrText2; font.pixelSize: 10; font.family: uiFont }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    width: 46; height: 20; radius: 3
                                    visible: player.queue_len > 0
                                    color: qClrMa.containsMouse ? clrSurf2 : "transparent"
                                    border.color: qClrMa.containsMouse ? clrBorder : "transparent"
                                    Text { anchors.centerIn: parent; text: "Clear"; color: clrText2; font.pixelSize: 10; font.family: uiFont }
                                    MouseArea { id: qClrMa; anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor; onClicked: player.queueClear() }
                                }
                            }
                        }

                        Item {
                            Layout.fillWidth: true; Layout.fillHeight: true

                            Text {
                                anchors.centerIn: parent; width: parent.width - 24
                                visible: queuePane.rows.length === 0
                                text: "Queue is empty.\nRight-click a song or album to add it."
                                horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                                color: clrText2; font.pixelSize: 10; font.family: uiFont
                            }

                            ListView {
                                id: queueList
                                anchors.fill: parent; clip: true
                                model: queuePane.rows
                                spacing: 0
                                boundsBehavior: Flickable.StopAtBounds
                                NumberAnimation{id:queueWheelAnim;target:queueList;property:"contentY";duration:window._wheelDuration;easing.type:Easing.OutCubic;onFinished:target.returnToBounds()}
                                WheelHandler{acceptedDevices:PointerDevice.Mouse;onWheel:function(ev){window.wheelScroll(queueList,queueWheelAnim,ev)}}
                                // reorder state. rows are never mutated mid-drag -
                                // the model only changes on release - so each row's
                                // offset is a plain binding on these three values and
                                // the untouched rows animate aside to open a gap.
                                property int  dragIndex: -1
                                property int  dropIndex: -1
                                property real dragOffset: 0
                                interactive: dragIndex < 0

                                // pointer tracking for the drag. positions are kept in
                                // the list's own content space, never relative to the
                                // row: the row moves as it is dragged, so a row-local
                                // delta would feed straight back into its own offset.
                                // content space also means an autoscroll step moves the
                                // row exactly as if the pointer had travelled.
                                property real dragPressY: 0   // content-space y at press
                                property real dragViewY:  0   // viewport y of the pointer

                                function updateDrag() {
                                    var from = dragIndex
                                    if (from < 0) return
                                    var dy = (dragViewY + contentY) - dragPressY
                                    var up = -from * queuePane.rowH
                                    var dn = (count - 1 - from) * queuePane.rowH
                                    dragOffset = Math.max(up, Math.min(dn, dy))
                                    dropIndex = Math.max(0, Math.min(count - 1,
                                        from + Math.round(dragOffset / queuePane.rowH)))
                                }

                                // drag past either end to scroll the queue along.
                                Timer {
                                    id: qAutoScroll
                                    interval: 16; repeat: true
                                    running: queueList.dragIndex >= 0 && step !== 0
                                    property real step: 0
                                    onTriggered: {
                                        var maxY = Math.max(0, queueList.contentHeight - queueList.height)
                                        var next = Math.max(0, Math.min(maxY, queueList.contentY + step))
                                        if (next === queueList.contentY) return
                                        queueList.contentY = next
                                        queueList.updateDrag()
                                    }
                                }

                                // the delegate is a fixed slot the ListView positions;
                                // the visible row is a child that floats inside it, so
                                // dragging never fights the view's own layout.
                                delegate: Item {
                                    id: qSlot
                                    width: queueList.width; height: queuePane.rowH
                                    required property int index
                                    required property var modelData
                                    readonly property bool held: queueList.dragIndex === index
                                    z: held ? 2 : 1

                                    Rectangle {
                                        id: qRow
                                        width: parent.width; height: parent.height
                                        readonly property int index: qSlot.index
                                        readonly property var modelData: qSlot.modelData
                                        readonly property bool held: qSlot.held

                                        // the dragged row tracks the pointer; the rows
                                        // between it and the drop slot step aside by one
                                        // row to show where it will land.
                                        y: {
                                            var from = queueList.dragIndex
                                            if (from < 0) return 0
                                            if (qSlot.index === from) return queueList.dragOffset
                                            var to = queueList.dropIndex
                                            if (from < to && qSlot.index > from && qSlot.index <= to) return -queuePane.rowH
                                            if (from > to && qSlot.index >= to && qSlot.index < from) return queuePane.rowH
                                            return 0
                                        }
                                        Behavior on y {
                                            enabled: !qRow.held
                                            NumberAnimation { duration: 130; easing.type: Easing.OutCubic }
                                        }

                                        color: held ? clrSurf2 : (qRowMa.containsMouse ? "#141414" : "transparent")
                                        Behavior on color { ColorAnimation { duration: 110 } }
                                        // lift the dragged row off the list.
                                        border.color: held ? clrBorder : "transparent"
                                        border.width: 1
                                        radius: held ? 3 : 0
                                        Rectangle { anchors.bottom:parent.bottom; anchors.left:parent.left; anchors.right:parent.right
                                            height:1; color:clrBorder; opacity:0.5; visible:!qRow.held }

                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 6; spacing: 8
                                            // grip: drawn rather than an icon, the bundled
                                            // symbol font is subset and has no drag glyph.
                                            Column {
                                                Layout.preferredWidth: 8; spacing: 2
                                                Repeater { model: 3
                                                    Rectangle { width: 8; height: 1
                                                    color: qRow.held ? clrAccent : (qRowMa.containsMouse ? clrText2 : "#3a3a3a")
                                                    Behavior on color { ColorAnimation { duration: 90 } } } }
                                            }
                                            Column {
                                                Layout.fillWidth: true; spacing: 1
                                                ScrollText { width: parent.width; text: qRow.modelData.title; textColor: clrText2; pixelSize: 12 }
                                                Text { width: parent.width; visible: qRow.modelData.artist !== ""
                                                    text: qRow.modelData.artist; color: "#3a3a3a"; font.pixelSize: 9
                                                    font.family: uiFont; elide: Text.ElideRight }
                                            }
                                            Text { text: qRow.modelData.duration; color: "#3a3a3a"; font.pixelSize: 10
                                                font.family: monoFont }
                                            Item {
                                                width: 18; height: 18
                                                MatIcon { anchors.centerIn: parent; name: "close"; size: 11
                                                    color: qRmMa.containsMouse ? clrText : "#3a3a3a" }
                                                MouseArea { id: qRmMa; anchors.fill: parent; hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: player.queueRemove(qRow.index) }
                                            }
                                        }

                                        MouseArea {
                                            id: qRowMa
                                            anchors.fill: parent; anchors.rightMargin: 26
                                            hoverEnabled: true
                                            cursorShape: qSlot.held ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                            // only past a few pixels does this become a
                                            // drag, so a plain click still plays the row.
                                            property bool armed: false

                                            function endDrag() {
                                                queueList.dragIndex = -1
                                                queueList.dropIndex = -1
                                                queueList.dragOffset = 0
                                                qAutoScroll.step = 0
                                                armed = false
                                            }

                                            onPressed: function(mouse) {
                                                queueList.dragViewY  = mapToItem(queueList, mouse.x, mouse.y).y
                                                queueList.dragPressY = queueList.dragViewY + queueList.contentY
                                                armed = false
                                            }
                                            onPositionChanged: function(mouse) {
                                                if (!pressed) return
                                                queueList.dragViewY = mapToItem(queueList, mouse.x, mouse.y).y
                                                if (!armed) {
                                                    var moved = (queueList.dragViewY + queueList.contentY) - queueList.dragPressY
                                                    if (Math.abs(moved) < 4) return
                                                    armed = true
                                                    queueList.dragIndex = qSlot.index
                                                }
                                                queueList.updateDrag()
                                                // ramp the autoscroll up as the pointer
                                                // pushes further past the edge.
                                                var edge = 26
                                                var y = queueList.dragViewY
                                                if (y < edge)                        qAutoScroll.step = -Math.min(14, (edge - y) * 0.45)
                                                else if (y > queueList.height - edge) qAutoScroll.step =  Math.min(14, (y - (queueList.height - edge)) * 0.45)
                                                else                                  qAutoScroll.step = 0
                                            }
                                            onReleased: {
                                                if (!armed) { player.queuePlayAt(qSlot.index); return }
                                                var from = queueList.dragIndex
                                                var to   = queueList.dropIndex
                                                endDrag()
                                                if (to >= 0 && to !== from) player.queueMove(from, to)
                                            }
                                            onCanceled: endDrag()
                                        }
                                    }
                                }

                                ScrollBar.vertical: ScrollBar {
                                    id: qScrollBar; policy: ScrollBar.AsNeeded
                                    contentItem: Rectangle { implicitWidth:4; radius:2; color:clrMuted
                                        visible:qScrollBar.size<1.0; opacity:qScrollBar.active?0.85:0.3
                                        Behavior on opacity{NumberAnimation{duration:200}} }
                                    background: Rectangle { color: "transparent" }
                                }
                            }
                        }
                    }
                }
            }

            // seek section
            Rectangle{Layout.fillWidth:true;height:1;color:clrBorder;visible:_view==="album"||player.is_playing}

            TextMetrics{id:timeMetrics;font.pixelSize:11;font.family:monoFont;text:"00:00"}

            // single compact row: current time / seek slider / total time
            RowLayout{
                Layout.fillWidth:true;Layout.leftMargin:14;Layout.rightMargin:14;Layout.topMargin:8;Layout.bottomMargin:6
                spacing:10;visible:_view==="album"||player.is_playing
                Text{text:formatTime(player.current_time);color:clrText;font.pixelSize:11;font.family:monoFont;Layout.preferredWidth:timeMetrics.advanceWidth;horizontalAlignment:Text.AlignLeft}
                Slider{id:seekSlider;Layout.fillWidth:true
                    implicitHeight:20;padding:0;from:0;to:Math.max(player.total_time,1)
                    enabled:player.total_tracks>0;onPressedChanged:{if(!pressed)player.seek(value)}
                    // value is pushed in rather than bound: a self-referencing
                    // `pressed?value:...` binding is a loop that newer qt drops,
                    // leaving the handle frozen and snapping back on release.
                    function syncValue(){if(!pressed)value=player.current_time}
                    Component.onCompleted:syncValue()
                    onToChanged:syncValue()
                    Connections{target:player;function onCurrent_timeChanged(){seekSlider.syncValue()}}
                    // the slider maps the pointer over availableWidth minus the
                    // handle, so the track is inset by the knob radius to match;
                    // otherwise the knob drifts off the cursor toward either end.
                    readonly property real knobR:5.5
                    readonly property real trackW:Math.max(1,availableWidth-2*knobR)
                    background:Item{implicitHeight:20
                        Rectangle{anchors.verticalCenter:parent.verticalCenter;x:seekSlider.knobR;width:seekSlider.trackW;height:3;radius:1;color:clrSurf2
                            Rectangle{id:seekFill;width:seekSlider.trackW*seekSlider.visualPosition;height:parent.height;radius:1;color:clrAccent
                                Behavior on width{enabled:!seekSlider.pressed;NumberAnimation{duration:60;easing.type:Easing.OutSine}}
                                Rectangle{anchors.top:parent.top;anchors.left:parent.left;anchors.right:parent.right;height:1;radius:1;color:"#ffffff";opacity:0.08}}
                            // ghost fill spanning playhead to previewed point.
                            Rectangle{
                                visible:seekSlider.previewOn&&!seekSlider.pressed
                                x:Math.min(seekFill.width,seekSlider.previewX-seekSlider.knobR)
                                width:Math.abs(seekSlider.previewX-seekSlider.knobR-seekFill.width)
                                height:parent.height;color:clrAccent;opacity:0.28
                            }}}
                    handle:Rectangle{x:seekSlider.knobR+seekSlider.visualPosition*seekSlider.trackW-width/2;y:seekSlider.availableHeight/2-height/2
                        width:11;height:11;radius:5.5;color:seekSlider.pressed?"#ffffff":clrAccent;visible:player.total_tracks>0
                        opacity:seekSlider.hovered||seekSlider.pressed?1.0:0.0
                        Behavior on opacity{NumberAnimation{duration:130}}
                        Behavior on color{ColorAnimation{duration:80}}
                        Rectangle{anchors.fill:parent;anchors.margins:-1;radius:parent.radius+1;color:"transparent";border.color:"#ffffff";border.width:1;opacity:0.08}}

                    // hover scrub preview
                    // the handle tracks playback, not the cursor, so the time
                    // under the pointer needs its own readout.
                    HoverHandler{id:seekHover;acceptedDevices:PointerDevice.Mouse|PointerDevice.TouchPad;cursorShape:Qt.PointingHandCursor}
                    readonly property real hoverFrac:Math.max(0,Math.min(1,(seekHover.point.position.x-knobR)/trackW))
                    // while dragging, follow the handle: the pointer can leave
                    // the slider mid-drag and the preview should still lead it.
                    readonly property real previewTime:pressed?value:hoverFrac*player.total_time
                    readonly property bool previewOn:(seekHover.hovered||pressed)&&player.total_tracks>0&&player.total_time>0

                    // position being previewed, in pixels along the track.
                    readonly property real previewX:knobR+(pressed?visualPosition:hoverFrac)*trackW

                    Rectangle{
                        id:seekTip
                        visible:opacity>0.01
                        opacity:seekSlider.previewOn?1.0:0.0
                        // rises slightly as it fades in rather than just appearing.
                        y:Math.round(-height-(seekSlider.previewOn?8:4))
                        Behavior on opacity{NumberAnimation{duration:110}}
                        Behavior on y{NumberAnimation{duration:140;easing.type:Easing.OutCubic}}
                        z:100
                        width:Math.round(seekTipText.implicitWidth)+16;height:20
                        color:clrBg;border.color:clrBorder;border.width:1
                        // clamped so the bubble stays over the track at both ends.
                        // rounded so the 1px border lands on whole pixels instead
                        // of straddling two rows and reading as 2px.
                        x:Math.round(Math.max(0,Math.min(seekSlider.width-width,seekSlider.previewX-width/2)))
                        Text{id:seekTipText;anchors.centerIn:parent;text:formatTime(seekSlider.previewTime)
                            color:clrText;font.pixelSize:10;font.family:monoFont}
                    }
                }
                Text{text:formatTime(player.total_time);color:clrText2;font.pixelSize:11;font.family:monoFont;Layout.preferredWidth:timeMetrics.advanceWidth;horizontalAlignment:Text.AlignRight}
            }

            // transport + volume
            Rectangle{Layout.fillWidth:true;height:1;color:clrBorder}
            Item{
                Layout.fillWidth:true;Layout.leftMargin:14;Layout.rightMargin:14;Layout.topMargin:10;Layout.bottomMargin:12
                Layout.preferredHeight:38
                // now playing: title / artist; click -> current song
                // anchored rather than laid out: a RowLayout hands surplus width
                // to its fillWidth children in proportion to their preferred size,
                // which would leave the transport sitting between its neighbours
                // instead of on the window's centre line.
                Item{
                    id:npSlot
                    anchors.left:parent.left; anchors.right:transportRow.left; anchors.rightMargin:12
                    anchors.verticalCenter:parent.verticalCenter
                    height:38
                    Column{
                        anchors.verticalCenter:parent.verticalCenter
                        anchors.left:parent.left; anchors.right:parent.right
                        spacing:2
                        visible: player.total_tracks>0 && player.current_track>=0
                        ScrollText{
                            width:parent.width
                            text:(player.track_titles[player.current_track]||"").trim()
                            textColor:npMa.containsMouse?clrAccent:clrText; pixelSize:12; bold:true
                        }
                        ScrollText{
                            width:parent.width
                            text:{
                                var rawArt=(player.track_artists[player.current_track]||"").trim()
                                var artist=rawArt.length>0?rawArt:(player.album_artist||"").trim()
                                if(player.is_single_file) return artist
                                var num=(player.current_track+1).toString().padStart(2,"0")
                                return artist.length>0 ? num+"  ·  "+artist : num+"  ·  "+(player.album_title||"").trim()
                            }
                            textColor:clrText2; pixelSize:10
                        }
                    }
                    MouseArea{
                        id:npMa; anchors.fill:parent; hoverEnabled:true
                        enabled: player.total_tracks>0 && player.current_track>=0
                        cursorShape: enabled?Qt.PointingHandCursor:Qt.ArrowCursor
                        onClicked:{
                            window._browseDir=""; window._browseAlbumName=""; window._view="album"
                            Qt.callLater(function(){
                                if(player.current_track>=0 && trackList.count>player.current_track)
                                    trackList.positionViewAtIndex(player.current_track, ListView.Center)
                            })
                        }
                    }
                }

                // transport, centred
                RowLayout{
                    id:transportRow
                    anchors.horizontalCenter:parent.horizontalCenter
                    anchors.verticalCenter:parent.verticalCenter
                    spacing:2
                    Item{width:30;height:30;opacity:(player.current_track>0||player.current_time>4)?1.0:0.26;Behavior on opacity{NumberAnimation{duration:160}}
                        MatIcon{anchors.centerIn:parent;name:"prev";size:14;color:clrText}
                        MouseArea{anchors.fill:parent;enabled:player.current_track>0||player.current_time>4;cursorShape:enabled?Qt.PointingHandCursor:Qt.ArrowCursor
                            onClicked:{if(player.current_time>4){player.seek(0)}else{var wp=player.is_playing;player.previousTrack();if(wp)player.playPause()}}}}
                    Rectangle{id:ppBtn;width:38;height:38;radius:4;color:ppMs.pressed?clrSurf2:ppMs.containsMouse?"#1c1c1c":clrSurface
                        opacity:player.total_tracks>0&&player.current_track>=0?1.0:0.32;border.color:clrBorder;border.width:1
                        Behavior on color{ColorAnimation{duration:90}}
                        Behavior on opacity{NumberAnimation{duration:150}}
                        MatIcon{anchors.centerIn:parent;size:14;color:clrText;name:player.is_playing?"pause":"play"}
                        MouseArea{id:ppMs;anchors.fill:parent;hoverEnabled:true;enabled:player.total_tracks>0&&player.current_track>=0;cursorShape:enabled?Qt.PointingHandCursor:Qt.ArrowCursor;onClicked:player.playPause()}}
                    Item{width:30;height:30;opacity:player.current_track>=0&&player.current_track<player.total_tracks-1?1.0:0.26;Behavior on opacity{NumberAnimation{duration:160}}
                        MatIcon{anchors.centerIn:parent;name:"next";size:14;color:clrText}
                        MouseArea{anchors.fill:parent;enabled:player.current_track>=0&&player.current_track<player.total_tracks-1;cursorShape:enabled?Qt.PointingHandCursor:Qt.ArrowCursor
                            onClicked:{var wp=player.is_playing;player.nextTrack();if(wp)player.playPause()}}}
                }

                // shuffle / repeat / queue / volume, right-aligned
                RowLayout{
                    id:rightControls
                    anchors.right:parent.right; anchors.verticalCenter:parent.verticalCenter
                    spacing:2
                Item{width:26;height:26
                    MatIcon{anchors.centerIn:parent;name:"shuffle";size:16
                        color:player.shuffle?clrAccent:(shufMa.containsMouse?clrText:clrText2)
                        Behavior on color{ColorAnimation{duration:90}}}
                    MouseArea{id:shufMa;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor
                        onClicked:player.toggleShuffle()}
                }
                Item{width:26;height:26
                    // repeat_mode: 0 off, 1 all, 2 one.
                    MatIcon{anchors.centerIn:parent;size:16
                        name:player.repeat_mode===2?"repeat-one":"repeat"
                        color:player.repeat_mode>0?clrAccent:(repMa.containsMouse?clrText:clrText2)
                        Behavior on color{ColorAnimation{duration:90}}}
                    MouseArea{id:repMa;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor
                        onClicked:player.cycleRepeat()}
                }
                Item{width:26;height:26
                    MatIcon{anchors.centerIn:parent;name:"queue";size:16
                        color:window.queueOpen||queueBtnMa.containsMouse?clrText:clrText2
                        Behavior on color{ColorAnimation{duration:90}}}
                    // marker so a queue built while the pane is shut is still visible.
                    Rectangle{visible:!window.queueOpen&&player.queue_len>0
                        anchors.right:parent.right;anchors.top:parent.top;anchors.rightMargin:3;anchors.topMargin:3
                        width:5;height:5;radius:2.5;color:clrAccent}
                    MouseArea{id:queueBtnMa;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor
                        onClicked:window.queueOpen=!window.queueOpen}
                }
                Item{width:26;height:26
                    MatIcon{anchors.centerIn:parent;size:16
                        color:volIconMa.containsMouse?clrText:clrText2
                        Behavior on color{ColorAnimation{duration:90}}
                        name:volSlider.value<=0.001?"volume-mute":(volSlider.value<0.5?"volume-low":"volume")}
                    MouseArea{id:volIconMa;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor
                        onClicked:window.toggleMute()}
                }
                Slider{id:volSlider;Layout.preferredWidth:88;implicitHeight:30;padding:0;from:0;to:1;value:1.0
                    Component.onCompleted:player.setVolumeLevel(1.0);onMoved:player.setVolumeLevel(value)
                    // inset by the knob radius so the knob stays under the cursor
                    // (see seekSlider).
                    readonly property real knobR:4.5
                    readonly property real trackW:Math.max(1,availableWidth-2*knobR)
                    // 5% per wheel notch. trackpads send many small deltas that add
                    // up the same way; `inverted` (natural scrolling) is undone so
                    // pushing up always means louder.
                    WheelHandler{
                        acceptedDevices:PointerDevice.Mouse|PointerDevice.TouchPad
                        onWheel:function(ev){
                            var d=Math.abs(ev.angleDelta.y)>=Math.abs(ev.angleDelta.x)?ev.angleDelta.y:-ev.angleDelta.x
                            if(ev.inverted)d=-d
                            window.volumeBy(d/120*0.05)
                        }
                    }
                    background:Item{implicitHeight:30;Rectangle{anchors.verticalCenter:parent.verticalCenter;x:volSlider.knobR;width:volSlider.trackW;height:3;radius:1;color:clrSurf2
                        Rectangle{width:volSlider.trackW*volSlider.visualPosition;height:parent.height;radius:1;color:clrText2
                            Rectangle{anchors.top:parent.top;anchors.left:parent.left;anchors.right:parent.right;height:1;radius:1;color:"#ffffff";opacity:0.08}}}}
                    handle:Rectangle{x:volSlider.knobR+volSlider.visualPosition*volSlider.trackW-width/2;y:volSlider.availableHeight/2-height/2;width:9;height:9;radius:4.5
                        color:volSlider.pressed?"#ffffff":clrText2;opacity:volSlider.hovered||volSlider.pressed?1.0:0.0
                        Behavior on opacity{NumberAnimation{duration:130}}
                        Behavior on color{ColorAnimation{duration:80}}}}
                }
            }
        }

        // item context menu (right-click on albums & folders)
        Rectangle {
            id: itemCtxMenu
            visible: false; z: 200
            width: 150; radius: 4; clip: true
            color: clrSurf2; border.color: clrBorder; border.width: 1
            height: ctxMenuCol.implicitHeight + 8
            property string targetPath: ""
            property string targetId: ""
            property string targetKind: ""
            property var menuItems: []

            function openAt(path, kind, mx, my, id) {
                targetPath = path
                targetId   = id || ""
                targetKind = kind
                var sj; try { sj = JSON.parse(library.settings_json.toString()) } catch(e) { sj = {} }
                var pinned  = (sj.pinned_paths    || []).some(function(p){ return p === path })
                var merged  = (sj.merged_folders  || []).some(function(p){ return p === path })
                var ign     = (sj.ignored_folders || []).some(function(p){ return p === path })
                var items = [{label: "Add to queue", action: "queue"}]
                // a single track only offers queueing; pin/merge/ignore are
                // folder-and-album concepts.
                if (kind !== "track") {
                    items.push(pinned ? {label: "Unpin",   action: "unpin"} : {label: "Pin",    action: "pin"})
                    if (kind === "folder") {
                        items.push(merged ? {label: "Unmerge",  action: "merge_remove"}  : {label: "Merge",  action: "merge"})
                        items.push(ign   ? {label: "Unignore", action: "ignore_remove"} : {label: "Ignore", action: "ignore"})
                    }
                }
                menuItems = items
                var h = items.length * 28 + 8
                var fx = mx; if (fx + width  > rootBg.width  - 4) fx = Math.max(4, mx - width)
                var fy = my; if (fy + h > rootBg.height - 4) fy = Math.max(4, my - h)
                x = fx; y = fy
                visible = true
            }

            Column {
                id: ctxMenuCol
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: parent.top; anchors.topMargin: 4
                Repeater {
                    model: itemCtxMenu.menuItems
                    Rectangle {
                        width: ctxMenuCol.width; height: 28
                        color: ctxRowMa.containsMouse ? clrSurface : "transparent"
                        Behavior on color { ColorAnimation { duration: 80 } }
                        Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 12
                            text: modelData.label; color: clrText; font.pixelSize: 12; font.family: uiFont }
                        MouseArea { id: ctxRowMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                itemCtxMenu.visible = false
                                if (modelData.action === "queue") {
                                    // an album resolves through its id (several albums
                                    // can share a directory); a folder queues by path.
                                    if (itemCtxMenu.targetKind === "album" && itemCtxMenu.targetId !== "")
                                        player.enqueuePaths(library.albumTrackPaths(itemCtxMenu.targetId))
                                    else
                                        player.enqueuePaths([itemCtxMenu.targetPath])
                                    window.queueOpen = true
                                } else {
                                    library.setFolderOption(itemCtxMenu.targetPath, modelData.action)
                                }
                            }
                        }
                    }
                }
            }
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.NoButton }
        }
        MouseArea {
            anchors.fill: parent; z: 199; visible: itemCtxMenu.visible
            acceptedButtons: Qt.LeftButton | Qt.RightButton; onClicked: itemCtxMenu.visible = false
        }

        // search filter dropdown, hung under the omnibar's filter button
        Rectangle {
            id: searchFilterMenu
            visible: false; z: 200
            width: 140; radius: 4; clip: true
            color: clrSurf2; border.color: clrBorder; border.width: 1
            height: filterMenuCol.implicitHeight + 8
            property int highlighted: 0

            function open() {
                var keys = window._searchFilters.map(function(f) { return f.key })
                highlighted = Math.max(0, keys.indexOf(window._searchFilter))
                var p = omniSearchFilter.mapToItem(rootBg, omniSearchFilter.width, omniSearchFilter.height)
                x = Math.max(4, Math.min(p.x - width, rootBg.width - width - 4))
                y = p.y + 4
                visible = true
            }
            function move(d) {
                var n = window._searchFilters.length
                highlighted = (highlighted + d + n) % n
            }
            function pick(i) {
                visible = false
                window.setSearchFilter(window._searchFilters[i].key)
                omniSearchInput.forceActiveFocus()
            }

            Column {
                id: filterMenuCol
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: parent.top; anchors.topMargin: 4
                Text {
                    text: "Search in"; color: clrText2
                    leftPadding: 12; topPadding: 2; bottomPadding: 4
                    font.pixelSize: 10; font.family: uiFont
                }
                Repeater {
                    model: window._searchFilters
                    Rectangle {
                        width: filterMenuCol.width; height: 28
                        color: searchFilterMenu.highlighted === index ? clrSurface : "transparent"
                        Behavior on color { ColorAnimation { duration: 80 } }
                        Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 12
                            text: modelData.label; color: clrText; font.pixelSize: 12; font.family: uiFont }
                        MatIcon { anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right; anchors.rightMargin: 10
                            visible: window._searchFilter === modelData.key
                            name: "check"; size: 12; color: clrText }
                        MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onEntered: searchFilterMenu.highlighted = index
                            onClicked: searchFilterMenu.pick(index) }
                    }
                }
            }
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.NoButton }
        }
        MouseArea {
            anchors.fill: parent; z: 199; visible: searchFilterMenu.visible
            acceptedButtons: Qt.LeftButton | Qt.RightButton; onClicked: searchFilterMenu.visible = false
        }

        // no disc popup
        Popup {
            id: noDiscPopup
            anchors.centerIn: parent; z: 300
            width: 260; height: 80; modal: true; focus: true
            background: Rectangle { color:clrSurf2; border.color:clrBorder; border.width:1; radius:6 }
            Column { anchors.centerIn:parent; spacing:8
                Text { anchors.horizontalCenter:parent.horizontalCenter; text:"No disc in drive"; color:clrText; font.pixelSize:13; font.family:uiFont; font.bold:true }
                Text { anchors.horizontalCenter:parent.horizontalCenter; text:"Insert a CD and try again"; color:clrText2; font.pixelSize:11; font.family:uiFont }
            }
        }

        // music dir popup
        Rectangle {
            id: musicDirPopup
            anchors.centerIn: parent; z: 300
            visible: !library.music_dir_set
            width: 380; height: 160; radius: 6
            color: clrSurf2; border.color: clrBorder; border.width: 1

            ColumnLayout {
                anchors.fill: parent; anchors.margins: 24; spacing: 14
                Text { text:"Where is your music?"; color:clrText; font.pixelSize:14; font.family:uiFont; font.bold:true; Layout.alignment:Qt.AlignHCenter }
                Text { text:"Kanae couldn't find a Music folder on this system."; color:clrText2; font.pixelSize:11; font.family:uiFont; Layout.alignment:Qt.AlignHCenter; wrapMode:Text.WordWrap; horizontalAlignment:Text.AlignHCenter; Layout.fillWidth:true }
                RowLayout { Layout.fillWidth:true; spacing:8
                    Rectangle {
                        Layout.fillWidth:true; height:28; radius:3; color:clrBg; border.color:clrBorder; border.width:1
                        TextInput {
                            id:musicDirInput; anchors.fill:parent; anchors.leftMargin:8; anchors.rightMargin:8
                            verticalAlignment:TextInput.AlignVCenter; color:clrText; font.pixelSize:11; font.family:uiFont; clip:true
                        }
                        Text { anchors.verticalCenter:parent.verticalCenter; anchors.left:parent.left; anchors.leftMargin:8
                            text:"Path to music folder"; color:clrText2; font.pixelSize:11; font.family:uiFont
                            visible:musicDirInput.text.length===0; opacity:0.5 }
                    }
                    Rectangle { width:28;height:28;radius:3;color:browseHov.containsMouse?clrSurf2:"transparent";border.color:clrBorder;border.width:1
                        Behavior on color{ColorAnimation{duration:100}}
                        Text{anchors.centerIn:parent;text:"\u2026";color:clrText2;font.pixelSize:14;font.family:uiFont}
                        MouseArea{id:browseHov;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onClicked:library.openFolderPicker()} }
                    Rectangle { width:52;height:28;radius:3;color:confirmHov.containsMouse?clrSurf2:clrSurface;border.color:clrBorder;border.width:1
                        Behavior on color{ColorAnimation{duration:100}}
                        Text{anchors.centerIn:parent;text:"OK";color:clrText;font.pixelSize:11;font.family:uiFont}
                        MouseArea{id:confirmHov;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor
                            onClicked:{ if(musicDirInput.text.length>0) library.setMusicDir(musicDirInput.text) }} }
                }
            }
        }

        // scan progress toast
        Rectangle {
            anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 12; z: 250
            visible: library.is_scanning && library.scan_message.length > 0
            width: toastText.implicitWidth + 24; height: 28; radius: 4
            color: clrSurface; border.color: clrBorder; border.width: 1
            opacity: visible ? 0.92 : 0
            Behavior on opacity { NumberAnimation { duration: 200 } }
            Row { anchors.centerIn:parent; spacing:8
                Shape {
                    width:14;height:14;anchors.verticalCenter:parent.verticalCenter
                    RotationAnimator on rotation{from:0;to:360;duration:900;loops:Animation.Infinite;running:library.is_scanning}
                    ShapePath{strokeColor:clrAccent;strokeWidth:1.5;fillColor:"transparent";capStyle:ShapePath.RoundCap
                        PathAngleArc{centerX:7;centerY:7;radiusX:5;radiusY:5;startAngle:-90;sweepAngle:250}}
                }
                Text{id:toastText;text:library.scan_message;color:clrAccent;font.pixelSize:11;font.family:uiFont;anchors.verticalCenter:parent.verticalCenter}
            }
        }


    }

    Timer{id:smtcInitTimer;interval:500;repeat:false;running:false;onTriggered:player.initSmtc()}
    Component.onCompleted:{player.scanDrives();player.setVolumeLevel(1.0);smtcInitTimer.start();library.init()
        player.setCrossfadeConfig(window._crossfadeOn,window._crossfadeSecs)}

    function formatTime(s){if(s<0)s=0;var m=Math.floor(s/60);var sec=Math.floor(s%60);return(m<10?"0":"")+m+":"+(sec<10?"0":"")+sec}
}

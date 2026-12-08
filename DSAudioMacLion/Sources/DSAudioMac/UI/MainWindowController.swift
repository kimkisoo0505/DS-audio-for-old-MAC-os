import Cocoa

final class MainWindowController: NSWindowController {
    var onLogout: (() -> Void)?

    // MARK: - Data State
    private enum ContentMode {
        case pins([PinItem])
        case songs([SongItem])
        case albums([AlbumItem])
        case artists([ArtistItem])
        case composers([ComposerItem])
        case genres([GenreItem])
        case folders([FolderItem])
        case playlists([PlaylistItem])
    }

    private struct HistoryEntry {
        let title: String
        let loader: () -> Void
    }

    private var currentSection: SidebarSection = .songs
    private var contentMode: ContentMode = .songs([])
    private var navStack: [HistoryEntry] = []
    private var currentLoader: (() -> Void)?
    private var folderStack: [(id: String?, name: String)] = [(nil, "폴더")]

    // MARK: - UI Components
    private let sidebarSections: [SidebarSection] = [
        .home, .random100, .songs, .albums, .recentAlbums,
        .artists, .composers, .genres, .folders, .playlists, .radio
    ]

    private let sidebarTable = NSTableView()
    private let contentTable = NSTableView()
    private let queueTable = NSTableView()

    private let headerTitleLabel = NSTextField(labelWithString: "모든 곡")
    private let backButton = NSButton(title: "← 뒤로", target: nil, action: nil)
    private let playAllButton = NSButton(title: "전체 재생", target: nil, action: nil)
    private let shuffleAllButton = NSButton(title: "셔플 재생", target: nil, action: nil)
    private let contentSpinner = NSProgressIndicator()
    private let emptyLabel = NSTextField(labelWithString: "")

    private let searchField = NSSearchField()
    private let libraryPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let qualityPopup = NSPopUpButton(frame: .zero, pullsDown: false)

    // Right Drawer (Queue & Lyrics)
    private let rightDrawer = NSView()
    private var rightDrawerWidthConstraint: NSLayoutConstraint!
    private var isDrawerOpen = false
    private let drawerSegment = NSSegmentedControl(labels: ["재생 대기열", "가사"], trackingMode: .selectOne, target: nil, action: nil)
    private let queueContainer = NSView()
    private let lyricsContainer = NSView()
    private let lyricsSourceLabel = NSTextField(labelWithString: "")
    private let lyricsScrollView = NSScrollView()
    private let lyricsTextView = NSTextView(frame: NSRect(x: 0, y: 0, width: 310, height: 400))
    private var currentLyrics: LyricsResult?
    private var activeLyricIndex: Int = -1
    private var lyricLineRanges: [NSRange] = []

    // Bottom Player Bar
    private let artworkView = NSImageView()
    private let nowTitleLabel = NSTextField(labelWithString: "재생 중인 곡 없음")
    private let nowArtistLabel = NSTextField(labelWithString: "DS audio")
    private let shuffleBtn = NSButton()
    private let prevBtn = LionTransportButton()
    private let playPauseBtn = LionTransportButton()
    private let nextBtn = LionTransportButton()
    private let repeatBtn = NSButton()
    private let currentTimeLabel = NSTextField(labelWithString: "0:00")
    private let durationLabel = NSTextField(labelWithString: "0:00")
    private let seekSlider = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
    private let volumeSlider = NSSlider(value: 0.85, minValue: 0, maxValue: 1, target: nil, action: nil)
    private let drawerToggleBtn = NSButton(title: "대기열/가사", target: nil, action: nil)
    private var isSeeking = false

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1140, height: 740),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "DS audio Lion"
        window.appearance = NSAppearance(named: .aqua)
        window.minSize = NSSize(width: 860, height: 560)
        window.center()
        super.init(window: window)

        AudioPlayerManager.shared.delegate = self
        setupUI()
        selectSidebarRow(2) // Start on "모든 곡"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - UI Setup

    private func setupUI() {
        guard let root = window?.contentView else { return }

        // Top Brushed Metal Toolbar Bar
        let topBar = LionMetalBarView()
        topBar.translatesAutoresizingMaskIntoConstraints = false

        // Bottom Brushed Metal Player Bar
        let bottomBar = LionMetalBarView()
        bottomBar.isBottomBar = true
        bottomBar.translatesAutoresizingMaskIntoConstraints = false

        // Middle Area (Sidebar + Content + Right Drawer)
        let middleView = NSView()
        middleView.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(topBar)
        root.addSubview(middleView)
        root.addSubview(bottomBar)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: root.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 48),

            bottomBar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            bottomBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bottomBar.heightAnchor.constraint(equalToConstant: 82),

            middleView.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            middleView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),
            middleView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            middleView.trailingAnchor.constraint(equalTo: root.trailingAnchor)
        ])

        setupTopBar(topBar)
        setupMiddleArea(middleView)
        setupBottomBar(bottomBar)
    }

    private func setupTopBar(_ bar: NSView) {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 10
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -14),
            stack.centerYAnchor.constraint(equalTo: bar.centerYAnchor)
        ])

        let userLabel = NSTextField(labelWithString: "\(SynologyAPI.shared.account) @ \(SynologyAPI.shared.baseURL)")
        userLabel.font = NSFont.systemFont(ofSize: 11)
        userLabel.textColor = .secondaryLabelColor
        userLabel.lineBreakMode = .byTruncatingMiddle
        userLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        searchField.placeholderString = "노래, 앨범, 아티스트 검색..."
        searchField.target = self
        searchField.action = #selector(searchSubmitted)
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.widthAnchor.constraint(equalToConstant: 230).isActive = true

        for scope in LibraryScope.allCases {
            libraryPopup.addItem(withTitle: scope.displayName)
        }
        if let idx = LibraryScope.allCases.firstIndex(of: SynologyAPI.shared.libraryScope) {
            libraryPopup.selectItem(at: idx)
        }
        libraryPopup.target = self
        libraryPopup.action = #selector(libraryChanged)

        for q in TranscodeQuality.allCases {
            qualityPopup.addItem(withTitle: q.displayName)
        }
        if let idx = TranscodeQuality.allCases.firstIndex(of: SynologyAPI.shared.transcodeQuality) {
            qualityPopup.selectItem(at: idx)
        }
        qualityPopup.target = self
        qualityPopup.action = #selector(qualityChanged)

        let refreshBtn = NSButton(title: "새로고침", target: self, action: #selector(refreshClicked))
        refreshBtn.bezelStyle = .rounded

        let logoutBtn = NSButton(title: "로그아웃", target: self, action: #selector(logoutClicked))
        logoutBtn.bezelStyle = .rounded

        stack.addArrangedSubview(userLabel)
        stack.addArrangedSubview(NSView())
        stack.addArrangedSubview(searchField)
        stack.addArrangedSubview(libraryPopup)
        stack.addArrangedSubview(qualityPopup)
        stack.addArrangedSubview(refreshBtn)
        stack.addArrangedSubview(logoutBtn)
    }

    private func setupMiddleArea(_ container: NSView) {
        // Sidebar (Mac OS X Lion Source List)
        let sidebar = LionSidebarBackgroundView()
        sidebar.translatesAutoresizingMaskIntoConstraints = false

        let sidebarScroll = NSScrollView()
        sidebarScroll.hasVerticalScroller = true
        sidebarScroll.drawsBackground = false
        sidebarScroll.translatesAutoresizingMaskIntoConstraints = false

        let sbCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("sidebar"))
        sbCol.width = 185
        sidebarTable.addTableColumn(sbCol)
        sidebarTable.headerView = nil
        sidebarTable.backgroundColor = .clear
        sidebarTable.rowHeight = 30
        sidebarTable.delegate = self
        sidebarTable.dataSource = self
        sidebarScroll.documentView = sidebarTable

        sidebar.addSubview(sidebarScroll)
        NSLayoutConstraint.activate([
            sidebarScroll.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 8),
            sidebarScroll.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -8),
            sidebarScroll.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor),
            sidebarScroll.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor)
        ])

        // Main Content Area
        let contentArea = NSView()
        contentArea.translatesAutoresizingMaskIntoConstraints = false

        let headerBar = NSView()
        headerBar.translatesAutoresizingMaskIntoConstraints = false

        headerTitleLabel.font = NSFont.systemFont(ofSize: 20, weight: .bold)
        headerTitleLabel.lineBreakMode = .byTruncatingTail

        backButton.bezelStyle = .rounded
        backButton.target = self
        backButton.action = #selector(backClicked)
        backButton.isHidden = true

        playAllButton.bezelStyle = .rounded
        playAllButton.target = self
        playAllButton.action = #selector(playAllClicked)
        playAllButton.isHidden = true

        shuffleAllButton.bezelStyle = .rounded
        shuffleAllButton.target = self
        shuffleAllButton.action = #selector(shuffleAllClicked)
        shuffleAllButton.isHidden = true

        contentSpinner.style = .spinning
        contentSpinner.controlSize = .small
        contentSpinner.isDisplayedWhenStopped = false

        let headerStack = NSStackView(views: [backButton, headerTitleLabel, contentSpinner, NSView(), playAllButton, shuffleAllButton])
        headerStack.orientation = .horizontal
        headerStack.spacing = 10
        headerStack.alignment = .centerY
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerStack)

        NSLayoutConstraint.activate([
            headerStack.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: 16),
            headerStack.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -16),
            headerStack.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor)
        ])

        let contentScroll = NSScrollView()
        contentScroll.hasVerticalScroller = true
        contentScroll.translatesAutoresizingMaskIntoConstraints = false

        contentTable.usesAlternatingRowBackgroundColors = true
        contentTable.rowHeight = 32
        contentTable.allowsMultipleSelection = false
        contentTable.delegate = self
        contentTable.dataSource = self
        contentTable.target = self
        contentTable.doubleAction = #selector(contentDoubleClicked)
        setupContentMenu()
        contentScroll.documentView = contentTable

        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.font = NSFont.systemFont(ofSize: 14)
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.isHidden = true

        contentArea.addSubview(headerBar)
        contentArea.addSubview(contentScroll)
        contentArea.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            headerBar.topAnchor.constraint(equalTo: contentArea.topAnchor),
            headerBar.leadingAnchor.constraint(equalTo: contentArea.leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: contentArea.trailingAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: 48),

            contentScroll.topAnchor.constraint(equalTo: headerBar.bottomAnchor),
            contentScroll.bottomAnchor.constraint(equalTo: contentArea.bottomAnchor),
            contentScroll.leadingAnchor.constraint(equalTo: contentArea.leadingAnchor),
            contentScroll.trailingAnchor.constraint(equalTo: contentArea.trailingAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: contentScroll.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: contentScroll.centerYAnchor)
        ])

        // Right Drawer
        setupRightDrawer()

        let sep1 = NSBox()
        sep1.boxType = .separator
        sep1.translatesAutoresizingMaskIntoConstraints = false

        let sep2 = NSBox()
        sep2.boxType = .separator
        sep2.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(sidebar)
        container.addSubview(sep1)
        container.addSubview(contentArea)
        container.addSubview(sep2)
        container.addSubview(rightDrawer)

        rightDrawerWidthConstraint = rightDrawer.widthAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            sidebar.topAnchor.constraint(equalTo: container.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            sidebar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 200),

            sep1.topAnchor.constraint(equalTo: container.topAnchor),
            sep1.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            sep1.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            sep1.widthAnchor.constraint(equalToConstant: 1),

            contentArea.topAnchor.constraint(equalTo: container.topAnchor),
            contentArea.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            contentArea.leadingAnchor.constraint(equalTo: sep1.trailingAnchor),
            contentArea.trailingAnchor.constraint(equalTo: sep2.leadingAnchor),

            sep2.topAnchor.constraint(equalTo: container.topAnchor),
            sep2.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            sep2.trailingAnchor.constraint(equalTo: rightDrawer.leadingAnchor),
            sep2.widthAnchor.constraint(equalToConstant: 1),

            rightDrawer.topAnchor.constraint(equalTo: container.topAnchor),
            rightDrawer.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            rightDrawer.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            rightDrawerWidthConstraint
        ])
    }

    private func setupRightDrawer() {
        rightDrawer.translatesAutoresizingMaskIntoConstraints = false

        drawerSegment.selectedSegment = 0
        drawerSegment.target = self
        drawerSegment.action = #selector(drawerTabChanged)
        drawerSegment.translatesAutoresizingMaskIntoConstraints = false

        let clearQueueBtn = NSButton(title: "비우기", target: self, action: #selector(clearQueueClicked))
        clearQueueBtn.bezelStyle = .rounded
        clearQueueBtn.controlSize = .small
        clearQueueBtn.translatesAutoresizingMaskIntoConstraints = false

        // Queue table
        queueContainer.translatesAutoresizingMaskIntoConstraints = false
        let qScroll = NSScrollView()
        qScroll.hasVerticalScroller = true
        qScroll.translatesAutoresizingMaskIntoConstraints = false
        let qCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("queue"))
        qCol.width = 270
        queueTable.addTableColumn(qCol)
        queueTable.headerView = nil
        queueTable.rowHeight = 42
        queueTable.delegate = self
        queueTable.dataSource = self
        queueTable.target = self
        queueTable.doubleAction = #selector(queueDoubleClicked)
        qScroll.documentView = queueTable

        queueContainer.addSubview(qScroll)
        queueContainer.addSubview(clearQueueBtn)
        NSLayoutConstraint.activate([
            qScroll.topAnchor.constraint(equalTo: queueContainer.topAnchor),
            qScroll.leadingAnchor.constraint(equalTo: queueContainer.leadingAnchor),
            qScroll.trailingAnchor.constraint(equalTo: queueContainer.trailingAnchor),
            qScroll.bottomAnchor.constraint(equalTo: clearQueueBtn.topAnchor, constant: -6),

            clearQueueBtn.trailingAnchor.constraint(equalTo: queueContainer.trailingAnchor, constant: -10),
            clearQueueBtn.bottomAnchor.constraint(equalTo: queueContainer.bottomAnchor, constant: -8)
        ])

        // Lyrics View (Warm Parchment Liner Notes)
        let paperBg = LionLyricsPaperView()
        paperBg.translatesAutoresizingMaskIntoConstraints = false
        lyricsContainer.addSubview(paperBg)
        NSLayoutConstraint.activate([
            paperBg.topAnchor.constraint(equalTo: lyricsContainer.topAnchor),
            paperBg.bottomAnchor.constraint(equalTo: lyricsContainer.bottomAnchor),
            paperBg.leadingAnchor.constraint(equalTo: lyricsContainer.leadingAnchor),
            paperBg.trailingAnchor.constraint(equalTo: lyricsContainer.trailingAnchor)
        ])

        lyricsContainer.translatesAutoresizingMaskIntoConstraints = false
        lyricsContainer.isHidden = true

        lyricsSourceLabel.font = NSFont.systemFont(ofSize: 11)
        lyricsSourceLabel.textColor = .secondaryLabelColor
        lyricsSourceLabel.lineBreakMode = .byTruncatingTail

        let reloadLyricsBtn = NSButton(title: "새로고침", target: self, action: #selector(reloadLyricsClicked))
        reloadLyricsBtn.bezelStyle = .rounded
        reloadLyricsBtn.controlSize = .small

        let lyricsHeader = NSStackView(views: [lyricsSourceLabel, NSView(), reloadLyricsBtn])
        lyricsHeader.orientation = .horizontal
        lyricsHeader.alignment = .centerY
        lyricsHeader.translatesAutoresizingMaskIntoConstraints = false

        lyricsScrollView.hasVerticalScroller = true
        lyricsScrollView.drawsBackground = false
        lyricsScrollView.translatesAutoresizingMaskIntoConstraints = false

        lyricsTextView.isEditable = false
        lyricsTextView.isSelectable = true
        lyricsTextView.drawsBackground = false
        lyricsTextView.minSize = NSSize(width: 0, height: 0)
        lyricsTextView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        lyricsTextView.isVerticallyResizable = true
        lyricsTextView.isHorizontallyResizable = false
        lyricsTextView.autoresizingMask = [.width]
        lyricsTextView.textContainer?.containerSize = NSSize(width: 300, height: CGFloat.greatestFiniteMagnitude)
        lyricsTextView.textContainer?.widthTracksTextView = true
        lyricsTextView.textContainer?.lineFragmentPadding = 4
        lyricsTextView.font = NSFont.systemFont(ofSize: 14)
        lyricsTextView.textContainerInset = NSSize(width: 12, height: 14)
        lyricsTextView.string = "재생 중인 곡이 없습니다."
        lyricsScrollView.documentView = lyricsTextView

        lyricsScrollView.contentView.postsBoundsChangedNotifications = false
        lyricsScrollView.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(lyricsClipFrameChanged),
            name: NSView.frameDidChangeNotification,
            object: lyricsScrollView.contentView
        )

        lyricsContainer.addSubview(lyricsHeader)
        lyricsContainer.addSubview(lyricsScrollView)
        NSLayoutConstraint.activate([
            lyricsHeader.topAnchor.constraint(equalTo: lyricsContainer.topAnchor),
            lyricsHeader.leadingAnchor.constraint(equalTo: lyricsContainer.leadingAnchor, constant: 12),
            lyricsHeader.trailingAnchor.constraint(equalTo: lyricsContainer.trailingAnchor, constant: -12),
            lyricsHeader.heightAnchor.constraint(equalToConstant: 24),

            lyricsScrollView.topAnchor.constraint(equalTo: lyricsHeader.bottomAnchor, constant: 4),
            lyricsScrollView.leadingAnchor.constraint(equalTo: lyricsContainer.leadingAnchor),
            lyricsScrollView.trailingAnchor.constraint(equalTo: lyricsContainer.trailingAnchor),
            lyricsScrollView.bottomAnchor.constraint(equalTo: lyricsContainer.bottomAnchor)
        ])

        rightDrawer.addSubview(drawerSegment)
        rightDrawer.addSubview(queueContainer)
        rightDrawer.addSubview(lyricsContainer)

        NSLayoutConstraint.activate([
            drawerSegment.topAnchor.constraint(equalTo: rightDrawer.topAnchor, constant: 10),
            drawerSegment.centerXAnchor.constraint(equalTo: rightDrawer.centerXAnchor),

            queueContainer.topAnchor.constraint(equalTo: drawerSegment.bottomAnchor, constant: 10),
            queueContainer.leadingAnchor.constraint(equalTo: rightDrawer.leadingAnchor),
            queueContainer.trailingAnchor.constraint(equalTo: rightDrawer.trailingAnchor),
            queueContainer.bottomAnchor.constraint(equalTo: rightDrawer.bottomAnchor),

            lyricsContainer.topAnchor.constraint(equalTo: drawerSegment.bottomAnchor, constant: 10),
            lyricsContainer.leadingAnchor.constraint(equalTo: rightDrawer.leadingAnchor),
            lyricsContainer.trailingAnchor.constraint(equalTo: rightDrawer.trailingAnchor),
            lyricsContainer.bottomAnchor.constraint(equalTo: rightDrawer.bottomAnchor)
        ])
    }

    private func setupBottomBar(_ bar: NSView) {
        let artFrame = LionArtworkFrameView()
        artFrame.translatesAutoresizingMaskIntoConstraints = false

        artworkView.image = IconHelper.musicNoteIcon(size: 30)
        artworkView.imageScaling = .scaleProportionallyUpOrDown
        artworkView.wantsLayer = true
        artworkView.layer?.cornerRadius = 3
        artworkView.layer?.masksToBounds = true
        artworkView.translatesAutoresizingMaskIntoConstraints = false
        artFrame.addSubview(artworkView)

        // Glossy Metallic Transport Buttons
        configureIconBtn(shuffleBtn, image: IconHelper.shuffleIcon(), action: #selector(shuffleToggled))
        prevBtn.image = IconHelper.prevIcon(size: 14)
        prevBtn.isBordered = false
        prevBtn.target = self
        prevBtn.action = #selector(prevClicked)
        prevBtn.translatesAutoresizingMaskIntoConstraints = false

        playPauseBtn.isPrimaryPlay = true
        playPauseBtn.image = IconHelper.playIcon(size: 18)
        playPauseBtn.isBordered = false
        playPauseBtn.target = self
        playPauseBtn.action = #selector(playPauseClicked)
        playPauseBtn.translatesAutoresizingMaskIntoConstraints = false

        nextBtn.image = IconHelper.nextIcon(size: 14)
        nextBtn.isBordered = false
        nextBtn.target = self
        nextBtn.action = #selector(nextClicked)
        nextBtn.translatesAutoresizingMaskIntoConstraints = false

        configureIconBtn(repeatBtn, image: IconHelper.repeatIcon(), action: #selector(repeatToggled))
        repeatBtn.toolTip = RepeatMode.off.label

        NSLayoutConstraint.activate([
            prevBtn.widthAnchor.constraint(equalToConstant: 30),
            prevBtn.heightAnchor.constraint(equalToConstant: 30),
            playPauseBtn.widthAnchor.constraint(equalToConstant: 38),
            playPauseBtn.heightAnchor.constraint(equalToConstant: 38),
            nextBtn.widthAnchor.constraint(equalToConstant: 30),
            nextBtn.heightAnchor.constraint(equalToConstant: 30)
        ])

        let transportRow = NSStackView(views: [shuffleBtn, prevBtn, playPauseBtn, nextBtn, repeatBtn])
        transportRow.orientation = .horizontal
        transportRow.spacing = 8
        transportRow.alignment = .centerY
        transportRow.translatesAutoresizingMaskIntoConstraints = false

        // iTunes 10 Recessed LCD Display
        let lcdView = LionLCDView()
        lcdView.translatesAutoresizingMaskIntoConstraints = false

        nowTitleLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .bold)
        nowTitleLabel.textColor = NSColor(calibratedRed: 0.14, green: 0.15, blue: 0.12, alpha: 1.0)
        nowTitleLabel.alignment = .center
        nowTitleLabel.lineBreakMode = .byTruncatingTail
        nowTitleLabel.translatesAutoresizingMaskIntoConstraints = false

        nowArtistLabel.font = NSFont.systemFont(ofSize: 11)
        nowArtistLabel.textColor = NSColor(calibratedRed: 0.34, green: 0.36, blue: 0.30, alpha: 1.0)
        nowArtistLabel.alignment = .center
        nowArtistLabel.lineBreakMode = .byTruncatingTail
        nowArtistLabel.translatesAutoresizingMaskIntoConstraints = false

        currentTimeLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        currentTimeLabel.textColor = NSColor(calibratedRed: 0.25, green: 0.27, blue: 0.22, alpha: 1.0)
        durationLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        durationLabel.textColor = NSColor(calibratedRed: 0.25, green: 0.27, blue: 0.22, alpha: 1.0)

        seekSlider.target = self
        seekSlider.action = #selector(seekChanged)
        seekSlider.isContinuous = true
        seekSlider.controlSize = .small

        let seekRow = NSStackView(views: [currentTimeLabel, seekSlider, durationLabel])
        seekRow.orientation = .horizontal
        seekRow.spacing = 8
        seekRow.alignment = .centerY
        seekRow.translatesAutoresizingMaskIntoConstraints = false

        lcdView.addSubview(nowTitleLabel)
        lcdView.addSubview(nowArtistLabel)
        lcdView.addSubview(seekRow)

        NSLayoutConstraint.activate([
            nowTitleLabel.topAnchor.constraint(equalTo: lcdView.topAnchor, constant: 5),
            nowTitleLabel.leadingAnchor.constraint(equalTo: lcdView.leadingAnchor, constant: 12),
            nowTitleLabel.trailingAnchor.constraint(equalTo: lcdView.trailingAnchor, constant: -12),

            nowArtistLabel.topAnchor.constraint(equalTo: nowTitleLabel.bottomAnchor, constant: 1),
            nowArtistLabel.leadingAnchor.constraint(equalTo: lcdView.leadingAnchor, constant: 12),
            nowArtistLabel.trailingAnchor.constraint(equalTo: lcdView.trailingAnchor, constant: -12),

            seekRow.bottomAnchor.constraint(equalTo: lcdView.bottomAnchor, constant: -5),
            seekRow.leadingAnchor.constraint(equalTo: lcdView.leadingAnchor, constant: 12),
            seekRow.trailingAnchor.constraint(equalTo: lcdView.trailingAnchor, constant: -12)
        ])

        volumeSlider.target = self
        volumeSlider.action = #selector(volumeChanged)
        volumeSlider.translatesAutoresizingMaskIntoConstraints = false
        volumeSlider.widthAnchor.constraint(equalToConstant: 90).isActive = true

        drawerToggleBtn.bezelStyle = .rounded
        drawerToggleBtn.target = self
        drawerToggleBtn.action = #selector(toggleDrawer)

        let rightControls = NSStackView(views: [volumeSlider, drawerToggleBtn])
        rightControls.orientation = .horizontal
        rightControls.spacing = 10
        rightControls.alignment = .centerY
        rightControls.translatesAutoresizingMaskIntoConstraints = false

        bar.addSubview(transportRow)
        bar.addSubview(artFrame)
        bar.addSubview(lcdView)
        bar.addSubview(rightControls)

        NSLayoutConstraint.activate([
            transportRow.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 14),
            transportRow.centerYAnchor.constraint(equalTo: bar.centerYAnchor),

            artFrame.leadingAnchor.constraint(equalTo: transportRow.trailingAnchor, constant: 14),
            artFrame.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            artFrame.widthAnchor.constraint(equalToConstant: 56),
            artFrame.heightAnchor.constraint(equalToConstant: 56),

            artworkView.topAnchor.constraint(equalTo: artFrame.topAnchor, constant: 3),
            artworkView.bottomAnchor.constraint(equalTo: artFrame.bottomAnchor, constant: -3),
            artworkView.leadingAnchor.constraint(equalTo: artFrame.leadingAnchor, constant: 3),
            artworkView.trailingAnchor.constraint(equalTo: artFrame.trailingAnchor, constant: -3),

            lcdView.centerXAnchor.constraint(equalTo: bar.centerXAnchor, constant: 20),
            lcdView.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            lcdView.widthAnchor.constraint(equalToConstant: 440),
            lcdView.heightAnchor.constraint(equalToConstant: 60),

            rightControls.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -14),
            rightControls.centerYAnchor.constraint(equalTo: bar.centerYAnchor)
        ])
    }

    private func configureIconBtn(_ btn: NSButton, image: NSImage, action: Selector) {
        btn.image = image
        btn.isBordered = false
        btn.bezelStyle = .regularSquare
        btn.target = self
        btn.action = action
    }

    private func setupContentMenu() {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "지금 재생", action: #selector(menuPlayNow), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "다음 곡으로 재생", action: #selector(menuPlayNext), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "대기열에 추가", action: #selector(menuAddToQueue), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        let rateMenu = NSMenu()
        for stars in 1...5 {
            let item = NSMenuItem(title: String(repeating: "★", count: stars), action: #selector(menuRateSong(_:)), keyEquivalent: "")
            item.tag = stars
            rateMenu.addItem(item)
        }
        let rateParent = NSMenuItem(title: "별점 설정", action: nil, keyEquivalent: "")
        rateParent.submenu = rateMenu
        menu.addItem(rateParent)
        contentTable.menu = menu
    }

    // MARK: - Navigation & Data Loading

    private func selectSidebarRow(_ row: Int) {
        guard row >= 0, row < sidebarSections.count else { return }
        sidebarTable.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        loadSection(sidebarSections[row])
    }

    private func loadSection(_ section: SidebarSection) {
        currentSection = section
        navStack.removeAll()
        folderStack = [(nil, "폴더")]
        let loader: () -> Void = { [weak self] in
            self?.performSectionLoad(section)
        }
        currentLoader = loader
        loader()
    }

    private func pushView(title: String, loader: @escaping () -> Void) {
        if let prev = currentLoader {
            navStack.append(HistoryEntry(title: headerTitleLabel.stringValue, loader: prev))
        }
        headerTitleLabel.stringValue = title
        currentLoader = loader
        loader()
    }

    private func performSectionLoad(_ section: SidebarSection) {
        headerTitleLabel.stringValue = section.title
        setContentLoading(true)

        switch section {
        case .home:
            SynologyAPI.shared.fetchPins { [weak self] res in
                self?.handleResult(res) { pins in
                    self?.showPins(pins)
                }
            }
        case .random100:
            SynologyAPI.shared.fetchRandom100 { [weak self] res in
                self?.handleResult(res) { songs in
                    self?.showSongs(songs)
                }
            }
        case .songs:
            SynologyAPI.shared.fetchSongs(limit: 1000) { [weak self] res in
                self?.handleResult(res) { songs in
                    self?.showSongs(songs)
                }
            }
        case .albums:
            SynologyAPI.shared.fetchAlbums(limit: 500) { [weak self] res in
                self?.handleResult(res) { albums in
                    self?.showAlbums(albums)
                }
            }
        case .recentAlbums:
            SynologyAPI.shared.fetchAlbums(limit: 50, sortBy: "time", sortDirection: "desc") { [weak self] res in
                self?.handleResult(res) { albums in
                    self?.showAlbums(albums)
                }
            }
        case .artists:
            SynologyAPI.shared.fetchArtists(limit: 500) { [weak self] res in
                self?.handleResult(res) { artists in
                    self?.showArtists(artists)
                }
            }
        case .composers:
            SynologyAPI.shared.fetchComposers(limit: 500) { [weak self] res in
                self?.handleResult(res) { composers in
                    self?.showComposers(composers)
                }
            }
        case .genres:
            SynologyAPI.shared.fetchGenres(limit: 500) { [weak self] res in
                self?.handleResult(res) { genres in
                    self?.showGenres(genres)
                }
            }
        case .folders:
            let currentFolder = folderStack.last?.id
            SynologyAPI.shared.fetchFolderItems(folderId: currentFolder) { [weak self] res in
                self?.handleResult(res) { items in
                    self?.showFolders(items)
                }
            }
        case .playlists:
            SynologyAPI.shared.fetchPlaylists { [weak self] res in
                self?.handleResult(res) { lists in
                    self?.showPlaylists(lists)
                }
            }
        case .radio:
            SynologyAPI.shared.fetchRadios { [weak self] res in
                self?.handleResult(res) { radios in
                    self?.showSongs(radios)
                }
            }
        case .search(let query):
            SynologyAPI.shared.searchSongs(query: query) { [weak self] res in
                self?.handleResult(res) { songs in
                    self?.showSongs(songs)
                }
            }
        }
    }

    private func handleResult<T>(_ result: Result<T, SynologyError>, onSuccess: (T) -> Void) {
        setContentLoading(false)
        switch result {
        case .success(let value):
            onSuccess(value)
        case .failure(let err):
            showAlert(title: "오류", message: err.localizedDescription)
        }
    }

    private func setContentLoading(_ loading: Bool) {
        if loading {
            contentSpinner.startAnimation(nil)
            emptyLabel.isHidden = true
        } else {
            contentSpinner.stopAnimation(nil)
        }
        backButton.isHidden = navStack.isEmpty && folderStack.count <= 1
    }

    // MARK: - Table Column Configuration

    private func configureColumns(_ specs: [(id: String, title: String, width: CGFloat)]) {
        for col in contentTable.tableColumns {
            contentTable.removeTableColumn(col)
        }
        contentTable.reloadData()
        for s in specs {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(s.id))
            col.title = s.title
            col.width = s.width
            col.minWidth = 60
            contentTable.addTableColumn(col)
        }
    }

    private func showSongs(_ songs: [SongItem]) {
        contentMode = .songs(songs)
        configureColumns([
            ("title", "제목", 280),
            ("artist", "아티스트", 180),
            ("album", "앨범", 200),
            ("duration", "시간", 65),
            ("rating", "별점", 85)
        ])
        playAllButton.isHidden = songs.isEmpty
        shuffleAllButton.isHidden = songs.isEmpty
        emptyLabel.stringValue = songs.isEmpty ? "표시할 곡이 없습니다." : ""
        emptyLabel.isHidden = !songs.isEmpty
        contentTable.reloadData()
    }

    private func showAlbums(_ albums: [AlbumItem]) {
        contentMode = .albums(albums)
        configureColumns([
            ("album", "앨범", 320),
            ("artist", "아티스트", 240),
            ("year", "연도", 80)
        ])
        playAllButton.isHidden = true
        shuffleAllButton.isHidden = true
        emptyLabel.stringValue = albums.isEmpty ? "앨범이 없습니다." : ""
        emptyLabel.isHidden = !albums.isEmpty
        contentTable.reloadData()
    }

    private func showArtists(_ artists: [ArtistItem]) {
        contentMode = .artists(artists)
        configureColumns([("name", "아티스트", 500)])
        playAllButton.isHidden = true
        shuffleAllButton.isHidden = true
        emptyLabel.stringValue = artists.isEmpty ? "아티스트가 없습니다." : ""
        emptyLabel.isHidden = !artists.isEmpty
        contentTable.reloadData()
    }

    private func showComposers(_ composers: [ComposerItem]) {
        contentMode = .composers(composers)
        configureColumns([("name", "작곡가", 500)])
        playAllButton.isHidden = true
        shuffleAllButton.isHidden = true
        emptyLabel.stringValue = composers.isEmpty ? "작곡가가 없습니다." : ""
        emptyLabel.isHidden = !composers.isEmpty
        contentTable.reloadData()
    }

    private func showGenres(_ genres: [GenreItem]) {
        contentMode = .genres(genres)
        configureColumns([("name", "장르", 500)])
        playAllButton.isHidden = true
        shuffleAllButton.isHidden = true
        emptyLabel.stringValue = genres.isEmpty ? "장르가 없습니다." : ""
        emptyLabel.isHidden = !genres.isEmpty
        contentTable.reloadData()
    }

    private func showFolders(_ items: [FolderItem]) {
        contentMode = .folders(items)
        configureColumns([
            ("name", "이름", 420),
            ("type", "유형", 120)
        ])
        let hasSongs = items.contains { !$0.isDir }
        playAllButton.isHidden = !hasSongs
        shuffleAllButton.isHidden = !hasSongs
        emptyLabel.stringValue = items.isEmpty ? "폴더가 비어 있습니다." : ""
        emptyLabel.isHidden = !items.isEmpty
        contentTable.reloadData()
    }

    private func showPlaylists(_ lists: [PlaylistItem]) {
        contentMode = .playlists(lists)
        configureColumns([
            ("name", "재생목록", 360),
            ("scope", "라이브러리", 120),
            ("type", "유형", 120)
        ])
        playAllButton.isHidden = true
        shuffleAllButton.isHidden = true
        emptyLabel.stringValue = lists.isEmpty ? "재생목록이 없습니다." : ""
        emptyLabel.isHidden = !lists.isEmpty
        contentTable.reloadData()
    }

    private func showPins(_ pins: [PinItem]) {
        contentMode = .pins(pins)
        configureColumns([
            ("name", "내 핀", 360),
            ("type", "유형", 160)
        ])
        playAllButton.isHidden = true
        shuffleAllButton.isHidden = true
        emptyLabel.stringValue = pins.isEmpty ? "고정된 항목(내 핀)이 없습니다." : ""
        emptyLabel.isHidden = !pins.isEmpty
        contentTable.reloadData()
    }

    // MARK: - Actions

    @objc private func searchSubmitted() {
        let q = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        sidebarTable.deselectAll(nil)
        loadSection(.search(q))
    }

    @objc private func libraryChanged() {
        let idx = libraryPopup.indexOfSelectedItem
        guard idx >= 0, idx < LibraryScope.allCases.count else { return }
        SynologyAPI.shared.libraryScope = LibraryScope.allCases[idx]
        currentLoader?()
    }

    @objc private func qualityChanged() {
        let idx = qualityPopup.indexOfSelectedItem
        guard idx >= 0, idx < TranscodeQuality.allCases.count else { return }
        SynologyAPI.shared.transcodeQuality = TranscodeQuality.allCases[idx]
    }

    @objc private func refreshClicked() {
        currentLoader?()
    }

    @objc private func logoutClicked() {
        AudioPlayerManager.shared.stop()
        SynologyAPI.shared.logout { [weak self] in
            self?.onLogout?()
        }
    }

    @objc private func backClicked() {
        if case .folders = contentMode, folderStack.count > 1 {
            folderStack.removeLast()
            headerTitleLabel.stringValue = folderStack.last?.name ?? "폴더"
            performSectionLoad(.folders)
            return
        }
        guard let prev = navStack.popLast() else { return }
        headerTitleLabel.stringValue = prev.title
        currentLoader = prev.loader
        prev.loader()
    }

    @objc private func playAllClicked() {
        let songs = currentSongsInView()
        guard !songs.isEmpty else { return }
        AudioPlayerManager.shared.isShuffled = false
        updateTransportButtons()
        AudioPlayerManager.shared.play(songs: songs, startIndex: 0)
    }

    @objc private func shuffleAllClicked() {
        let songs = currentSongsInView()
        guard !songs.isEmpty else { return }
        AudioPlayerManager.shared.isShuffled = true
        updateTransportButtons()
        let start = Int.random(in: 0..<songs.count)
        AudioPlayerManager.shared.play(songs: songs, startIndex: start)
    }

    private func currentSongsInView() -> [SongItem] {
        switch contentMode {
        case .songs(let songs): return songs
        case .folders(let items): return items.compactMap { $0.song }
        default: return []
        }
    }

    @objc private func contentDoubleClicked() {
        let row = contentTable.clickedRow
        guard row >= 0 else { return }

        switch contentMode {
        case .songs(let songs):
            AudioPlayerManager.shared.play(songs: songs, startIndex: row)
        case .albums(let albums):
            let album = albums[row]
            pushView(title: album.name) { [weak self] in
                self?.setContentLoading(true)
                SynologyAPI.shared.fetchSongs(limit: 500, album: album.name, albumArtist: album.albumArtist) { res in
                    self?.handleResult(res) { songs in self?.showSongs(songs) }
                }
            }
        case .artists(let artists):
            let artist = artists[row]
            pushView(title: artist.name) { [weak self] in
                self?.setContentLoading(true)
                SynologyAPI.shared.fetchAlbums(limit: 500, artist: artist.name) { res in
                    self?.handleResult(res) { albums in self?.showAlbums(albums) }
                }
            }
        case .composers(let composers):
            let composer = composers[row]
            pushView(title: composer.name) { [weak self] in
                self?.setContentLoading(true)
                SynologyAPI.shared.fetchAlbums(limit: 500, composer: composer.name) { res in
                    self?.handleResult(res) { albums in self?.showAlbums(albums) }
                }
            }
        case .genres(let genres):
            let genre = genres[row]
            pushView(title: genre.name) { [weak self] in
                self?.setContentLoading(true)
                SynologyAPI.shared.fetchAlbums(limit: 500, genre: genre.name) { res in
                    self?.handleResult(res) { albums in self?.showAlbums(albums) }
                }
            }
        case .playlists(let lists):
            let pl = lists[row]
            pushView(title: pl.name) { [weak self] in
                self?.setContentLoading(true)
                SynologyAPI.shared.fetchPlaylistSongs(playlistId: pl.id) { res in
                    self?.handleResult(res) { songs in self?.showSongs(songs) }
                }
            }
        case .folders(let items):
            let item = items[row]
            if item.isDir {
                folderStack.append((item.id, item.name))
                headerTitleLabel.stringValue = item.name
                performSectionLoad(.folders)
            } else {
                let songs = items.compactMap { $0.song }
                if let idx = songs.firstIndex(where: { $0.id == item.song?.id }) {
                    AudioPlayerManager.shared.play(songs: songs, startIndex: idx)
                }
            }
        case .pins(let pins):
            let pin = pins[row]
            handlePinSelection(pin)
        }
    }

    private func handlePinSelection(_ pin: PinItem) {
        let type = pin.type.lowercased()
        let artist = pin.criteria["artist"]
        let album = pin.criteria["album"]
        let genre = pin.criteria["genre"]
        let composer = pin.criteria["composer"]

        pushView(title: pin.name) { [weak self] in
            self?.setContentLoading(true)
            if type == "folder", let fid = pin.criteria["id"] {
                SynologyAPI.shared.fetchFolderItems(folderId: fid) { res in
                    self?.handleResult(res) { items in self?.showFolders(items) }
                }
            } else if type == "playlist", let pid = pin.criteria["id"] {
                SynologyAPI.shared.fetchPlaylistSongs(playlistId: pid) { res in
                    self?.handleResult(res) { songs in self?.showSongs(songs) }
                }
            } else if album != nil {
                SynologyAPI.shared.fetchSongs(limit: 500, album: album, artist: artist, genre: genre, composer: composer) { res in
                    self?.handleResult(res) { songs in self?.showSongs(songs) }
                }
            } else {
                SynologyAPI.shared.fetchAlbums(limit: 500, artist: artist, genre: genre, composer: composer) { res in
                    self?.handleResult(res) { albums in self?.showAlbums(albums) }
                }
            }
        }
    }

    // MARK: - Context Menu Actions

    private func selectedSongForMenu() -> SongItem? {
        let row = contentTable.clickedRow >= 0 ? contentTable.clickedRow : contentTable.selectedRow
        guard row >= 0 else { return nil }
        switch contentMode {
        case .songs(let songs): return row < songs.count ? songs[row] : nil
        case .folders(let items): return row < items.count ? items[row].song : nil
        default: return nil
        }
    }

    @objc private func menuPlayNow() {
        guard let song = selectedSongForMenu() else { return }
        AudioPlayerManager.shared.play(songs: [song], startIndex: 0)
    }

    @objc private func menuPlayNext() {
        guard let song = selectedSongForMenu() else { return }
        AudioPlayerManager.shared.playNext(song)
    }

    @objc private func menuAddToQueue() {
        guard let song = selectedSongForMenu() else { return }
        AudioPlayerManager.shared.appendToQueue([song])
    }

    @objc private func menuRateSong(_ sender: NSMenuItem) {
        let row = contentTable.clickedRow >= 0 ? contentTable.clickedRow : contentTable.selectedRow
        guard let song = selectedSongForMenu() else { return }
        let rating = sender.tag
        SynologyAPI.shared.setRating(songId: song.id, rating: rating) { [weak self] _ in
            if case .songs(var list) = self?.contentMode, row >= 0, row < list.count {
                list[row].rating = rating
                self?.contentMode = .songs(list)
                self?.contentTable.reloadData()
            }
        }
    }

    // MARK: - Player Bar & Drawer Actions

    @objc private func playPauseClicked() {
        AudioPlayerManager.shared.togglePlayPause()
    }

    @objc private func nextClicked() {
        AudioPlayerManager.shared.next()
    }

    @objc private func prevClicked() {
        AudioPlayerManager.shared.previous()
    }

    @objc private func shuffleToggled() {
        AudioPlayerManager.shared.isShuffled.toggle()
        updateTransportButtons()
    }

    @objc private func repeatToggled() {
        AudioPlayerManager.shared.repeatMode = AudioPlayerManager.shared.repeatMode.next
        updateTransportButtons()
    }

    @objc private func seekChanged(_ sender: NSSlider) {
        guard let event = NSApp.currentEvent else { return }
        if event.type == .leftMouseDown { isSeeking = true }
        let dur = AudioPlayerManager.shared.duration
        if dur > 0 {
            let target = sender.doubleValue * dur
            currentTimeLabel.stringValue = formatSeconds(target)
            if event.type == .leftMouseUp {
                isSeeking = false
                AudioPlayerManager.shared.seek(to: target)
            }
        } else if event.type == .leftMouseUp {
            isSeeking = false
        }
    }

    @objc private func volumeChanged(_ sender: NSSlider) {
        AudioPlayerManager.shared.volume = sender.floatValue
    }

    @objc private func toggleDrawer() {
        isDrawerOpen.toggle()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            rightDrawerWidthConstraint.animator().constant = isDrawerOpen ? 330 : 0
        }, completionHandler: { [weak self] in
            self?.syncLyricsTextWidth()
        })
    }

    @objc private func lyricsClipFrameChanged() {
        syncLyricsTextWidth()
    }

    private func syncLyricsTextWidth() {
        let w = max(100, lyricsScrollView.contentSize.width)
        if abs(lyricsTextView.frame.width - w) > 1 {
            lyricsTextView.setFrameSize(NSSize(width: w, height: max(lyricsTextView.frame.height, lyricsScrollView.contentSize.height)))
            lyricsTextView.textContainer?.containerSize = NSSize(width: w, height: CGFloat.greatestFiniteMagnitude)
        }
    }

    @objc private func drawerTabChanged() {
        let showQueue = drawerSegment.selectedSegment == 0
        queueContainer.isHidden = !showQueue
        lyricsContainer.isHidden = showQueue
    }

    @objc private func reloadLyricsClicked() {
        guard let song = AudioPlayerManager.shared.currentSong else { return }
        loadLyrics(for: song)
    }

    private func loadLyrics(for song: SongItem) {
        currentLyrics = nil
        activeLyricIndex = -1
        lyricLineRanges = []
        lyricsSourceLabel.stringValue = "검색 중..."
        setPlainLyricsMessage("가사를 불러오는 중...")

        SynologyAPI.shared.fetchLyrics(song: song) { [weak self] result in
            guard let self = self, AudioPlayerManager.shared.currentSong?.id == song.id else { return }
            guard let result = result, !result.lines.isEmpty else {
                self.lyricsSourceLabel.stringValue = ""
                self.setPlainLyricsMessage("등록된 가사가 없습니다.")
                return
            }
            self.currentLyrics = result
            self.lyricsSourceLabel.stringValue = result.source
            self.renderLyrics(activeIndex: -1)
            self.updateSyncedLyrics(at: AudioPlayerManager.shared.currentTime)
        }
    }

    private func setPlainLyricsMessage(_ message: String) {
        let pStyle = NSMutableParagraphStyle()
        pStyle.alignment = .center
        let attr = NSAttributedString(
            string: "\n\n\(message)",
            attributes: [
                .font: NSFont.systemFont(ofSize: 13),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: pStyle
            ]
        )
        lyricsTextView.textStorage?.setAttributedString(attr)
    }

    private func renderLyrics(activeIndex: Int) {
        guard let lyrics = currentLyrics else { return }
        let pStyle = NSMutableParagraphStyle()
        pStyle.lineSpacing = 6
        pStyle.paragraphSpacing = 6
        pStyle.alignment = .center

        let fullAttr = NSMutableAttributedString()
        var ranges: [NSRange] = []

        for (idx, line) in lyrics.lines.enumerated() {
            let isActive = lyrics.isSynced && idx == activeIndex
            let font = isActive
                ? NSFont.systemFont(ofSize: 15, weight: .bold)
                : NSFont.systemFont(ofSize: 13.5, weight: .regular)
            let color: NSColor
            if lyrics.isSynced {
                color = isActive
                    ? NSColor(calibratedRed: 0.10, green: 0.36, blue: 0.72, alpha: 1.0)
                    : NSColor(calibratedRed: 0.42, green: 0.39, blue: 0.35, alpha: 1.0)
            } else {
                color = NSColor(calibratedRed: 0.16, green: 0.14, blue: 0.12, alpha: 1.0)
            }
            let text = line.text + (idx < lyrics.lines.count - 1 ? "\n" : "")
            let start = fullAttr.length
            let lineAttr = NSAttributedString(
                string: text,
                attributes: [
                    .font: font,
                    .foregroundColor: color,
                    .paragraphStyle: pStyle
                ]
            )
            fullAttr.append(lineAttr)
            ranges.append(NSRange(location: start, length: (text as NSString).length))
        }

        lyricLineRanges = ranges
        lyricsTextView.textStorage?.setAttributedString(fullAttr)
    }

    private func updateSyncedLyrics(at currentTime: Double) {
        guard let lyrics = currentLyrics, lyrics.isSynced, !lyrics.lines.isEmpty else { return }
        var matched = -1
        for (idx, line) in lyrics.lines.enumerated() {
            if let t = line.time, t <= currentTime + 0.25 {
                matched = idx
            } else {
                break
            }
        }
        guard matched != activeLyricIndex else { return }
        activeLyricIndex = matched
        renderLyrics(activeIndex: matched)
        if matched >= 0, matched < lyricLineRanges.count {
            let range = lyricLineRanges[matched]
            lyricsTextView.scrollRangeToVisible(range)
        }
    }

    @objc private func queueDoubleClicked() {
        let row = queueTable.clickedRow
        guard row >= 0 else { return }
        AudioPlayerManager.shared.playAt(index: row)
    }

    @objc private func clearQueueClicked() {
        AudioPlayerManager.shared.clearQueue()
    }

    private func updateTransportButtons() {
        let isShuf = AudioPlayerManager.shared.isShuffled
        shuffleBtn.alphaValue = isShuf ? 1.0 : 0.45
        shuffleBtn.toolTip = isShuf ? "셔플 켜짐" : "셔플 끔"

        let rep = AudioPlayerManager.shared.repeatMode
        repeatBtn.alphaValue = rep == .off ? 0.45 : 1.0
        repeatBtn.toolTip = rep.label
    }

    private func formatSeconds(_ sec: Double) -> String {
        guard sec.isFinite && sec >= 0 else { return "0:00" }
        let total = Int(sec)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        if let w = window {
            alert.beginSheetModal(for: w, completionHandler: nil)
        } else {
            alert.runModal()
        }
    }
}

// MARK: - AudioPlayerDelegate

extension MainWindowController: AudioPlayerDelegate {
    func playerDidChangeTrack(_ song: SongItem?) {
        guard let song = song else {
            nowTitleLabel.stringValue = "재생 중인 곡 없음"
            nowArtistLabel.stringValue = "DS audio"
            artworkView.image = IconHelper.musicNoteIcon(size: 32)
            currentLyrics = nil
            activeLyricIndex = -1
            lyricsSourceLabel.stringValue = ""
            setPlainLyricsMessage("재생 중인 곡이 없습니다.")
            queueTable.reloadData()
            return
        }

        nowTitleLabel.stringValue = song.title
        nowArtistLabel.stringValue = "\(song.artist) — \(song.album)"
        artworkView.image = IconHelper.musicNoteIcon(size: 32)
        queueTable.reloadData()

        let coverURL = SynologyAPI.shared.songCoverURL(songId: song.id)
        SynologyAPI.shared.loadImage(url: coverURL) { [weak self] img in
            if let img = img, AudioPlayerManager.shared.currentSong?.id == song.id {
                self?.artworkView.image = img
            }
        }

        loadLyrics(for: song)
    }

    func playerDidChangePlayState(_ isPlaying: Bool) {
        playPauseBtn.image = isPlaying ? IconHelper.pauseIcon(size: 22) : IconHelper.playIcon(size: 22)
    }

    func playerDidUpdateProgress(current: Double, duration: Double) {
        guard !isSeeking else { return }
        currentTimeLabel.stringValue = formatSeconds(current)
        durationLabel.stringValue = formatSeconds(duration)
        seekSlider.doubleValue = duration > 0 ? min(1.0, max(0.0, current / duration)) : 0.0
        updateSyncedLyrics(at: current)
    }

    func playerDidUpdateQueue() {
        queueTable.reloadData()
        updateTransportButtons()
    }

    func playerDidFail(error: String) {
        showAlert(title: "재생 오류", message: error)
    }
}

// MARK: - NSTableViewDataSource & NSTableViewDelegate

extension MainWindowController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        if tableView === sidebarTable {
            return sidebarSections.count
        }
        if tableView === queueTable {
            return AudioPlayerManager.shared.queue.count
        }
        switch contentMode {
        case .pins(let items): return items.count
        case .songs(let items): return items.count
        case .albums(let items): return items.count
        case .artists(let items): return items.count
        case .composers(let items): return items.count
        case .genres(let items): return items.count
        case .folders(let items): return items.count
        case .playlists(let items): return items.count
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row >= 0 else { return nil }

        if tableView === sidebarTable {
            guard row < sidebarSections.count else { return nil }
            let cell = NSTextField(labelWithString: sidebarSections[row].title)
            cell.font = NSFont.systemFont(ofSize: 13, weight: .medium)
            cell.lineBreakMode = .byTruncatingTail
            return cell
        }

        if tableView === queueTable {
            let queue = AudioPlayerManager.shared.queue
            guard row < queue.count else { return nil }
            let song = queue[row]
            let isCur = row == AudioPlayerManager.shared.currentIndex
            let container = NSStackView()
            container.orientation = .vertical
            container.alignment = .leading
            container.spacing = 1
            let t = NSTextField(labelWithString: (isCur ? "▶ " : "") + song.title)
            t.font = NSFont.systemFont(ofSize: 12, weight: isCur ? .bold : .regular)
            t.textColor = isCur ? .controlAccentColor : .labelColor
            t.lineBreakMode = .byTruncatingTail
            let a = NSTextField(labelWithString: song.artist)
            a.font = NSFont.systemFont(ofSize: 11)
            a.textColor = .secondaryLabelColor
            a.lineBreakMode = .byTruncatingTail
            container.addArrangedSubview(t)
            container.addArrangedSubview(a)
            return container
        }

        let colId = tableColumn?.identifier.rawValue ?? ""
        let text: String
        switch contentMode {
        case .songs(let songs):
            guard row < songs.count else { return nil }
            let s = songs[row]
            switch colId {
            case "title": text = s.title
            case "artist": text = s.artist
            case "album": text = s.album
            case "duration": text = s.formattedDuration
            case "rating": text = s.rating > 0 ? String(repeating: "★", count: min(5, s.rating)) : ""
            default: text = ""
            }
        case .albums(let albums):
            guard row < albums.count else { return nil }
            let a = albums[row]
            switch colId {
            case "album": text = a.name
            case "artist": text = a.displayArtist
            case "year": text = a.year > 0 ? "\(a.year)" : "-"
            default: text = ""
            }
        case .artists(let artists):
            guard row < artists.count else { return nil }
            text = artists[row].name
        case .composers(let composers):
            guard row < composers.count else { return nil }
            text = composers[row].name
        case .genres(let genres):
            guard row < genres.count else { return nil }
            text = genres[row].name
        case .folders(let items):
            guard row < items.count else { return nil }
            let f = items[row]
            if colId == "name" {
                text = (f.isDir ? "📁 " : "🎵 ") + f.name
            } else {
                text = f.isDir ? "폴더" : (f.song?.formattedDuration ?? "오디오")
            }
        case .playlists(let lists):
            guard row < lists.count else { return nil }
            let p = lists[row]
            switch colId {
            case "name": text = p.name
            case "scope": text = p.isPersonal ? "개인" : "그룹"
            case "type": text = p.isSmart ? "스마트" : "일반"
            default: text = ""
            }
        case .pins(let pins):
            guard row < pins.count else { return nil }
            let p = pins[row]
            text = colId == "name" ? "📌 \(p.name)" : p.type
        }

        let lbl = NSTextField(labelWithString: text)
        lbl.font = NSFont.systemFont(ofSize: 13)
        lbl.lineBreakMode = .byTruncatingTail
        return lbl
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        if tableView === sidebarTable {
            return LionSidebarRowView()
        }
        return nil
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard let tv = notification.object as? NSTableView, tv === sidebarTable else { return }
        let row = sidebarTable.selectedRow
        guard row >= 0, row < sidebarSections.count else { return }
        loadSection(sidebarSections[row])
    }
}

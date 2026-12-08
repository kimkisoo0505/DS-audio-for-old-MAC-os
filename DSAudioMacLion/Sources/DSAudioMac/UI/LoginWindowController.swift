import Cocoa

final class LoginWindowController: NSWindowController {
    var onLoginSuccess: (() -> Void)?

    private let hostField = NSTextField()
    private let portField = NSTextField()
    private let httpsCheck = NSButton(checkboxWithTitle: "HTTPS 사용", target: nil, action: nil)
    private let trustCertCheck = NSButton(checkboxWithTitle: "자체 서명 인증서 신뢰", target: nil, action: nil)
    private let accountField = NSTextField()
    private let passwordField = NSSecureTextField()
    private let otpLabel = NSTextField(labelWithString: "OTP 코드 (2단계 인증):")
    private let otpField = NSTextField()
    private let rememberCheck = NSButton(checkboxWithTitle: "비밀번호 저장 (Keychain)", target: nil, action: nil)
    private let autoLoginCheck = NSButton(checkboxWithTitle: "자동 로그인", target: nil, action: nil)
    private let loginButton = NSButton(title: "로그인", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private let spinner = NSProgressIndicator()

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 470),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "DS audio Lion - Synology NAS 로그인"
        window.appearance = NSAppearance(named: .aqua)
        window.center()
        super.init(window: window)
        setupUI()
        loadSavedProfile()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        guard let contentView = window?.contentView else { return }

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 24),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -28),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -20)
        ])

        // Header
        let headerRow = NSStackView()
        headerRow.orientation = .horizontal
        headerRow.spacing = 12
        headerRow.alignment = .centerY

        let iconView = NSImageView()
        iconView.image = NSApp.applicationIconImage
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 48).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 48).isActive = true

        let titleCol = NSStackView()
        titleCol.orientation = .vertical
        titleCol.alignment = .leading
        titleCol.spacing = 2
        let titleLbl = NSTextField(labelWithString: "DS audio")
        titleLbl.font = NSFont.systemFont(ofSize: 20, weight: .bold)
        let subLbl = NSTextField(labelWithString: "Synology Audio Station for macOS")
        subLbl.font = NSFont.systemFont(ofSize: 12)
        subLbl.textColor = .secondaryLabelColor
        titleCol.addArrangedSubview(titleLbl)
        titleCol.addArrangedSubview(subLbl)

        headerRow.addArrangedSubview(iconView)
        headerRow.addArrangedSubview(titleCol)
        stack.addArrangedSubview(headerRow)

        let sep = NSBox()
        sep.boxType = .separator
        stack.addArrangedSubview(sep)
        sep.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // Host & Port
        hostField.placeholderString = "IP, 도메인 또는 QuickConnect ID (예: 192.168.0.10)"
        portField.placeholderString = "5000"
        portField.stringValue = "5000"

        let hostRow = labeledField("주소 / QC ID:", field: hostField)
        stack.addArrangedSubview(hostRow)
        hostRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let portRow = NSStackView()
        portRow.orientation = .horizontal
        portRow.spacing = 10
        portRow.alignment = .centerY
        let portLbl = NSTextField(labelWithString: "포트:")
        portLbl.alignment = .right
        portLbl.widthAnchor.constraint(equalToConstant: 95).isActive = true
        portField.widthAnchor.constraint(equalToConstant: 80).isActive = true

        httpsCheck.target = self
        httpsCheck.action = #selector(httpsToggled)

        portRow.addArrangedSubview(portLbl)
        portRow.addArrangedSubview(portField)
        portRow.addArrangedSubview(httpsCheck)
        stack.addArrangedSubview(portRow)

        let certRow = NSStackView()
        certRow.orientation = .horizontal
        let spacer = NSView()
        spacer.widthAnchor.constraint(equalToConstant: 95).isActive = true
        certRow.addArrangedSubview(spacer)
        certRow.addArrangedSubview(trustCertCheck)
        stack.addArrangedSubview(certRow)

        // Account & Password
        accountField.placeholderString = "Synology 계정"
        passwordField.placeholderString = "비밀번호"
        let accRow = labeledField("계정:", field: accountField)
        let pwRow = labeledField("비밀번호:", field: passwordField)
        stack.addArrangedSubview(accRow)
        stack.addArrangedSubview(pwRow)
        accRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        pwRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // OTP (hidden initially)
        otpField.placeholderString = "6자리 OTP 코드"
        let otpRow = NSStackView()
        otpRow.orientation = .horizontal
        otpRow.spacing = 10
        otpRow.alignment = .centerY
        otpLabel.alignment = .right
        otpLabel.widthAnchor.constraint(equalToConstant: 95).isActive = true
        otpRow.addArrangedSubview(otpLabel)
        otpRow.addArrangedSubview(otpField)
        otpRow.isHidden = true
        otpRow.identifier = NSUserInterfaceItemIdentifier("otpRow")
        stack.addArrangedSubview(otpRow)
        otpRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // Options
        rememberCheck.state = .on
        let optRow = NSStackView()
        optRow.orientation = .horizontal
        optRow.spacing = 16
        let optSpacer = NSView()
        optSpacer.widthAnchor.constraint(equalToConstant: 85).isActive = true
        optRow.addArrangedSubview(optSpacer)
        optRow.addArrangedSubview(rememberCheck)
        optRow.addArrangedSubview(autoLoginCheck)
        stack.addArrangedSubview(optRow)

        // Status & Login Button
        statusLabel.textColor = .systemRed
        statusLabel.font = NSFont.systemFont(ofSize: 12)
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 2
        stack.addArrangedSubview(statusLabel)
        statusLabel.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let btnRow = NSStackView()
        btnRow.orientation = .horizontal
        btnRow.spacing = 12
        btnRow.alignment = .centerY

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false

        loginButton.bezelStyle = .rounded
        loginButton.keyEquivalent = "\r"
        loginButton.target = self
        loginButton.action = #selector(loginClicked)
        loginButton.widthAnchor.constraint(equalToConstant: 110).isActive = true

        let flex = NSView()
        btnRow.addArrangedSubview(flex)
        btnRow.addArrangedSubview(spinner)
        btnRow.addArrangedSubview(loginButton)
        stack.addArrangedSubview(btnRow)
        btnRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func labeledField(_ title: String, field: NSTextField) -> NSStackView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 10
        row.alignment = .centerY
        let lbl = NSTextField(labelWithString: title)
        lbl.alignment = .right
        lbl.widthAnchor.constraint(equalToConstant: 95).isActive = true
        row.addArrangedSubview(lbl)
        row.addArrangedSubview(field)
        return row
    }

    private func loadSavedProfile() {
        guard let saved = KeychainHelper.loadProfile() else { return }
        let p = saved.profile
        hostField.stringValue = p.host
        portField.stringValue = p.port
        httpsCheck.state = p.useHTTPS ? .on : .off
        trustCertCheck.state = p.trustSelfSigned ? .on : .off
        accountField.stringValue = p.account
        rememberCheck.state = p.rememberPassword ? .on : .off
        autoLoginCheck.state = p.autoLogin ? .on : .off
        if let pw = saved.password {
            passwordField.stringValue = pw
        }
        if p.autoLogin, !p.host.isEmpty, !p.account.isEmpty, !(saved.password ?? "").isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                self?.loginClicked()
            }
        }
    }

    @objc private func httpsToggled() {
        let isHTTPS = httpsCheck.state == .on
        if isHTTPS && portField.stringValue == "5000" {
            portField.stringValue = "5001"
        } else if !isHTTPS && portField.stringValue == "5001" {
            portField.stringValue = "5000"
        }
    }

    @objc private func loginClicked() {
        let host = hostField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let port = portField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let account = accountField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = passwordField.stringValue
        let otp = otpField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !host.isEmpty, !account.isEmpty, !password.isEmpty else {
            statusLabel.stringValue = "서버 주소, 계정, 비밀번호를 모두 입력해 주세요."
            return
        }

        statusLabel.stringValue = ""
        setLoading(true)

        let useHTTPS = httpsCheck.state == .on
        let trustCert = trustCertCheck.state == .on

        SynologyAPI.shared.connectAndLogin(
            hostInput: host,
            portInput: port,
            useHTTPS: useHTTPS,
            trustSelfSigned: trustCert,
            account: account,
            password: password,
            otpCode: otp.isEmpty ? nil : otp
        ) { [weak self] result in
            guard let self = self else { return }
            self.setLoading(false)
            switch result {
            case .success:
                let profile = SavedConnectionProfile(
                    host: host,
                    port: port,
                    useHTTPS: useHTTPS,
                    trustSelfSigned: trustCert,
                    account: account,
                    rememberPassword: self.rememberCheck.state == .on,
                    autoLogin: self.autoLoginCheck.state == .on
                )
                KeychainHelper.saveProfile(profile, password: password)
                self.onLoginSuccess?()
            case .failure(let err):
                if case .otpRequired = err {
                    self.showOTPField()
                }
                self.statusLabel.stringValue = err.localizedDescription
            }
        }
    }

    private func showOTPField() {
        if let stack = window?.contentView?.subviews.first as? NSStackView {
            for view in stack.arrangedSubviews {
                if view.identifier?.rawValue == "otpRow" {
                    view.isHidden = false
                    window?.makeFirstResponder(otpField)
                    break
                }
            }
        }
    }

    private func setLoading(_ loading: Bool) {
        loginButton.isEnabled = !loading
        if loading {
            spinner.startAnimation(nil)
        } else {
            spinner.stopAnimation(nil)
        }
    }
}

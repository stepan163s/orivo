import SwiftUI

extension SettingsView {
    var compactSettingsView: some View {
        VStack(spacing: 0) {
            navigationHeader

            Divider()
                .background(OrivoTheme.borderDefault)

            ZStack {
                if let serviceId = selectedLogServiceId {
                    LogConsoleView(serviceId: serviceId, activeLogServiceId: $selectedLogServiceId)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 14)
                        .transition(.move(edge: .trailing))
                } else if showingParserSettings {
                    ScrollView(.vertical, showsIndicators: false) {
                        parserSettingsView
                            .padding(.horizontal, 24)
                            .padding(.vertical, 14)
                    }
                    .transition(.move(edge: .trailing))
                } else if showingExternalSettings {
                    ScrollView(.vertical, showsIndicators: false) {
                        compactExternalSettingsView
                            .padding(.horizontal, 24)
                            .padding(.vertical, 14)
                    }
                    .transition(.move(edge: .trailing))
                } else if showingAdvanced {
                    ScrollView(.vertical, showsIndicators: false) {
                        advancedView
                            .padding(.horizontal, 24)
                            .padding(.vertical, 14)
                    }
                    .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        mainSettingsView
                            .padding(.horizontal, 24)
                            .padding(.vertical, 14)
                    }
                    .transition(.move(edge: .leading))
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(width: 340, height: 400)
        .background(OrivoTheme.bgWindow)
        .animation(.easeInOut(duration: 0.25), value: showingAdvanced)
        .animation(.easeInOut(duration: 0.25), value: showingParserSettings)
        .animation(.easeInOut(duration: 0.25), value: showingExternalSettings)
        .animation(.easeInOut(duration: 0.25), value: selectedLogServiceId)
    }

    var navigationHeader: some View {
        ZStack {
            Text(currentTitle)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(OrivoTheme.textPrimary)

            HStack {
                Button(action: handleBackAction) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(OrivoTheme.accentColor)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 10)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
                .padding(.leading, 70)

                Spacer()
            }

            if selectedLogServiceId != nil {
                HStack {
                    Spacer()
                    Button(action: triggerClearLogs) {
                        Text(loc.tr("clear"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(OrivoTheme.accentColor)
                    }
                    .buttonStyle(PlainButtonStyle())
                    .padding(.trailing, 24)
                }
            }
        }
        .frame(height: 48)
        .padding(.top, 16)
    }

    var mainSettingsView: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(loc.tr("general"))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(OrivoTheme.textTertiary)

                Toggle(loc.tr("launch_login"), isOn: Binding(
                    get: { settingsManager.settings.launchAtLogin },
                    set: { settingsManager.updateSetting(\.launchAtLogin, value: $0) }
                ))
                .toggleStyle(CheckboxToggleStyle())

                HStack(spacing: 12) {
                    Toggle(loc.tr("check_updates"), isOn: $updater.automaticallyChecksForUpdates)
                        .toggleStyle(CheckboxToggleStyle())

                    Spacer()

                    Button(action: {
                        updater.checkForUpdates()
                    }) {
                        Text("Проверить сейчас")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.1))
                            .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                }

                Toggle(loc.tr("open_library_launch"), isOn: Binding(
                    get: { settingsManager.settings.openLibraryOnLaunch },
                    set: { settingsManager.updateSetting(\.openLibraryOnLaunch, value: $0) }
                ))
                .toggleStyle(CheckboxToggleStyle())

                Toggle(loc.tr("quit_on_close"), isOn: Binding(
                    get: { settingsManager.settings.quitOnClose },
                    set: { settingsManager.updateSetting(\.quitOnClose, value: $0) }
                ))
                .toggleStyle(CheckboxToggleStyle())
            }
            .font(.system(size: 13))

            HStack {
                Text(loc.tr("language"))
                    .foregroundColor(OrivoTheme.textSecondary)
                Spacer()
                Picker("", selection: $loc.currentLanguage) {
                    Text(loc.tr("english")).tag("en")
                    Text(loc.tr("russian")).tag("ru")
                }
                .pickerStyle(SegmentedPickerStyle())
                .frame(width: 140)
            }
            .font(.system(size: 13))
            .padding(.top, 2)

            HStack {
                Text(loc.currentLanguage == "ru" ? "Каталог" : "Catalog")
                    .foregroundColor(OrivoTheme.textSecondary)
                Spacer()
                Picker("", selection: $catalogInterfaceMode) {
                    Text(loc.currentLanguage == "ru" ? "Нативный" : "Native").tag("native")
                    Text("Lampa Web").tag("lampa")
                }
                .pickerStyle(SegmentedPickerStyle())
                .frame(width: 160)
            }
            .font(.system(size: 13))
            .padding(.top, 2)


            Button(action: { showingParserSettings = true }) {
                HStack {
                    Text(loc.currentLanguage == "ru" ? "Источники и Парсер (API)" : "Sources & Parser (API)")
                        .foregroundColor(OrivoTheme.textSecondary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10))
                        .foregroundColor(OrivoTheme.textTertiary)
                }
            }
            .buttonStyle(PlainButtonStyle())
            .font(.system(size: 13))
            .padding(.top, 2)

            Button(action: { showingExternalSettings = true }) {
                HStack {
                    Text(loc.currentLanguage == "ru" ? "Внешние сервера" : "External Servers")
                        .foregroundColor(OrivoTheme.textSecondary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10))
                        .foregroundColor(OrivoTheme.textTertiary)
                }
            }
            .buttonStyle(PlainButtonStyle())
            .font(.system(size: 13))
            .padding(.top, 2)

            Divider()
                .background(OrivoTheme.borderDefault)

            VStack(alignment: .leading, spacing: 8) {
                Text(loc.tr("components"))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(OrivoTheme.textTertiary)

                ForEach(serviceManager.services) { service in
                    let status = serviceManager.statuses[service.id] ?? .stopped
                    HStack {
                        Button(action: { openServiceWebUI(serviceId: service.id) }) {
                            HStack(spacing: 4) {
                                Text(service.name)
                                    .underline()
                                Image(systemName: "arrow.up.forward.square")
                                    .font(.system(size: 10))
                            }
                            .foregroundColor(OrivoTheme.accentColor)
                        }
                        .buttonStyle(PlainButtonStyle())

                        Spacer()

                        Text(loc.tr(status.rawValue.lowercased()))
                            .foregroundColor(status.isRunning ? .green : OrivoTheme.textTertiary)
                    }
                    .font(.system(size: 13))
                    .padding(.vertical, 1)
                }
            }

            Divider()
                .background(OrivoTheme.borderDefault)

            VStack(alignment: .leading, spacing: 6) {
                Text(loc.tr("local_network"))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(OrivoTheme.textTertiary)

                HStack {
                    Text(loc.tr("mac_ip"))
                        .foregroundColor(OrivoTheme.textSecondary)
                    Spacer()
                    Text(NetworkUtils.getLocalIPAddress())
                        .foregroundColor(OrivoTheme.textPrimary)
                        .textSelection(.enabled)
                }
                .font(.system(size: 13))
            }

            Divider()
                .background(OrivoTheme.borderDefault)

            Button(action: { showingAdvanced = true }) {
                HStack {
                    Text(loc.tr("advanced_dots"))
                        .font(.system(size: 12))
                        .foregroundColor(OrivoTheme.accentColor)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10))
                        .foregroundColor(OrivoTheme.textTertiary)
                }
            }
            .buttonStyle(PlainButtonStyle())
        }
    }

    var advancedView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(loc.tr("system_logs"))
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(OrivoTheme.textTertiary)

            ForEach(serviceManager.services) { service in
                Button(action: { selectedLogServiceId = service.id }) {
                    HStack {
                        Text("\(service.name) " + loc.tr("log_stream"))
                            .foregroundColor(OrivoTheme.textSecondary)
                        Spacer()
                        Image(systemName: "terminal")
                            .foregroundColor(OrivoTheme.textTertiary)
                    }
                    .font(.system(size: 13))
                    .padding(.vertical, 4)
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
    }

    var parserSettingsView: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(loc.currentLanguage == "ru" ? "НАСТРОЙКИ TORRSERVER" : "TORRSERVER SETTINGS")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(OrivoTheme.textTertiary)

                Toggle(loc.currentLanguage == "ru" ? "Использовать TorrServer" : "Use TorrServer", isOn: Binding(
                    get: { settingsManager.settings.useTorrServer },
                    set: { settingsManager.updateSetting(\.useTorrServer, value: $0) }
                ))
                .toggleStyle(CheckboxToggleStyle())
                .font(.system(size: 13))

                if settingsManager.settings.useTorrServer {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(loc.currentLanguage == "ru" ? "Локальный порт TorrServer из URL (после перезапуска)" : "TorrServer Host URL")
                            .font(.system(size: 11))
                            .foregroundColor(OrivoTheme.textSecondary)

                        TextField("http://127.0.0.1:8090", text: Binding(
                            get: { settingsManager.settings.torrserverHost },
                            set: { settingsManager.updateSetting(\.torrserverHost, value: $0) }
                        ))
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .font(.system(size: 12))
                    }
                    .padding(.leading, 18)
                }
            }

            Divider()
                .background(OrivoTheme.borderDefault)

            VStack(alignment: .leading, spacing: 6) {
                Text(loc.currentLanguage == "ru" ? "НАСТРОЙКИ JACKETT" : "JACKETT SETTINGS")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(OrivoTheme.textTertiary)

                Toggle(loc.currentLanguage == "ru" ? "Использовать Jackett" : "Use Jackett", isOn: Binding(
                    get: { settingsManager.settings.useJackett },
                    set: { settingsManager.updateSetting(\.useJackett, value: $0) }
                ))
                .toggleStyle(CheckboxToggleStyle())
                .font(.system(size: 13))

                if settingsManager.settings.useJackett {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(loc.currentLanguage == "ru" ? "Локальный порт Jackett из URL (после перезапуска)" : "Jackett Host URL")
                            .font(.system(size: 11))
                            .foregroundColor(OrivoTheme.textSecondary)

                        TextField("http://127.0.0.1:9117", text: Binding(
                            get: { settingsManager.settings.jackettHost },
                            set: { settingsManager.updateSetting(\.jackettHost, value: $0) }
                        ))
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .font(.system(size: 12))
                    }
                    .padding(.leading, 18)
                }
            }

            Divider()
                .background(OrivoTheme.borderDefault)

            VStack(alignment: .leading, spacing: 8) {
                Text(loc.currentLanguage == "ru" ? "АКТИВНЫЕ ИНДЕКСАТОРЫ JACKETT" : "ACTIVE JACKETT INDEXERS")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(OrivoTheme.textTertiary)

                if isLoadingIndexers {
                    HStack {
                        Spacer()
                        ProgressView().scaleEffect(0.8)
                        Spacer()
                    }
                    .padding(.vertical, 8)
                } else if indexers.isEmpty {
                    Text(loc.currentLanguage == "ru" ? "Индексаторы не найдены." : "No indexers found.")
                        .font(.system(size: 11))
                        .foregroundColor(OrivoTheme.textSecondary)
                } else {
                    ForEach(indexers) { indexer in
                        HStack(spacing: 8) {
                            Circle()
                                .fill((indexer.configured ?? false) ? Color.green : Color.gray)
                                .frame(width: 6, height: 6)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(indexer.name ?? "Без названия")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(OrivoTheme.textPrimary)

                                if let desc = indexer.description, !desc.isEmpty {
                                    Text(desc)
                                        .font(.system(size: 10))
                                        .foregroundColor(OrivoTheme.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            Text((indexer.configured ?? false) ? (loc.currentLanguage == "ru" ? "Активен" : "Active") : (loc.currentLanguage == "ru" ? "Не активен" : "Inactive"))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor((indexer.configured ?? false) ? Color.green : OrivoTheme.textTertiary)
                        }
                        .padding(6)
                        .background(Color.white.opacity(0.03))
                        .cornerRadius(4)
                    }
                }
            }
        }
        .task {
            loadIndexers()
        }
    }

    var compactExternalSettingsView: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(loc.currentLanguage == "ru" ? "РЕЖИМ ВНЕШНИХ СЕРВЕРОВ" : "EXTERNAL SERVERS MODE")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(OrivoTheme.textTertiary)

                Toggle(loc.currentLanguage == "ru" ? "Использовать внешние сервера" : "Use External Servers", isOn: Binding(
                    get: { settingsManager.settings.useExternalServers },
                    set: { newValue in
                        settingsManager.updateSetting(\.useExternalServers, value: newValue)
                        if newValue {
                            serviceManager.stopAllServices()
                        } else {
                            serviceManager.startAllAutoStartServices()
                        }
                    }
                ))
                .toggleStyle(CheckboxToggleStyle())
                .font(.system(size: 13))

                Text(loc.currentLanguage == "ru"
                    ? "Локальные службы будут остановлены."
                    : "Local services will be stopped.")
                    .font(.system(size: 10))
                    .foregroundColor(OrivoTheme.textSecondary)
                    .padding(.leading, 18)
            }

            if settingsManager.settings.useExternalServers {
                Divider()
                    .background(OrivoTheme.borderDefault)

                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(loc.currentLanguage == "ru" ? "Внешняя Lampa URL (опция)" : "External Lampa URL (Optional)")
                            .font(.system(size: 11))
                            .foregroundColor(OrivoTheme.textSecondary)
                        TextField("http://lampa.mx", text: Binding(
                            get: { settingsManager.settings.externalLampaURL },
                            set: { settingsManager.updateSetting(\.externalLampaURL, value: $0) }
                        ))
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .font(.system(size: 11))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(loc.currentLanguage == "ru" ? "Внешний TorrServer URL" : "External TorrServer URL")
                            .font(.system(size: 11))
                            .foregroundColor(OrivoTheme.textSecondary)
                        TextField("http://192.168.1.100:8090", text: Binding(
                            get: { settingsManager.settings.externalTorrServerHost },
                            set: { settingsManager.updateSetting(\.externalTorrServerHost, value: $0) }
                        ))
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .font(.system(size: 11))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(loc.currentLanguage == "ru" ? "Внешний Jackett URL" : "External Jackett URL")
                            .font(.system(size: 11))
                            .foregroundColor(OrivoTheme.textSecondary)
                        TextField("http://192.168.1.100:9117", text: Binding(
                            get: { settingsManager.settings.externalJackettHost },
                            set: { settingsManager.updateSetting(\.externalJackettHost, value: $0) }
                        ))
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .font(.system(size: 11))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(loc.currentLanguage == "ru" ? "API-ключ Jackett" : "Jackett API Key")
                            .font(.system(size: 11))
                            .foregroundColor(OrivoTheme.textSecondary)
                        TextField("API-ключ", text: Binding(
                            get: { settingsManager.settings.externalJackettApiKey },
                            set: { settingsManager.updateSetting(\.externalJackettApiKey, value: $0) }
                        ))
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .font(.system(size: 11))
                    }
                }
            }
        }
    }


    var currentTitle: String {
        if let serviceId = selectedLogServiceId {
            let name = serviceManager.services.first(where: { $0.id == serviceId })?.name ?? "Service"
            return "\(name) Log"
        } else if showingParserSettings {
            return loc.currentLanguage == "ru" ? "Парсер и Jackett" : "Parser & Jackett"
        } else if showingExternalSettings {
            return loc.currentLanguage == "ru" ? "Внешние сервера" : "External Servers"
        } else if showingAdvanced {
            return loc.tr("advanced")
        } else {
            return loc.tr("settings")
        }
    }
}

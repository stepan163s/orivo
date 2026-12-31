import SwiftUI

extension SettingsView {
    @ViewBuilder
    var largeParserCategory: some View {
        VStack(alignment: .leading, spacing: 20) {
            // TorrServer group
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Встроенный TorrServer")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white.opacity(0.4))
                    Spacer()
                    Button("Открыть Web UI") {
                        openServiceWebUI(serviceId: "torrserver")
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.blue)
                    .buttonStyle(PlainButtonStyle())
                }

                Toggle(loc.currentLanguage == "ru" ? "Использовать встроенный TorrServer" : "Use TorrServer", isOn: Binding(
                    get: { settingsManager.settings.useTorrServer },
                    set: { settingsManager.updateSetting(\.useTorrServer, value: $0) }
                ))
                .toggleStyle(CheckboxToggleStyle())

                if settingsManager.settings.useTorrServer {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(loc.currentLanguage == "ru" ? "Локальный порт TorrServer из URL (после перезапуска)" : "TorrServer Host URL")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.6))

                        TextField("http://127.0.0.1:8090", text: Binding(
                            get: { settingsManager.settings.torrserverHost },
                            set: { settingsManager.updateSetting(\.torrserverHost, value: $0) }
                        ))
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .font(.system(size: 12))
                    }
                    .padding(.top, 4)
                }
            }
            .padding(16)
            .background(Color.white.opacity(0.04))
            .cornerRadius(12)

            // Jackett group
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Интеграция Jackett")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white.opacity(0.4))
                    Spacer()
                    Button("Открыть Web UI") {
                        openServiceWebUI(serviceId: "jackett")
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.blue)
                    .buttonStyle(PlainButtonStyle())
                }

                Toggle(loc.currentLanguage == "ru" ? "Использовать Jackett" : "Use Jackett", isOn: Binding(
                    get: { settingsManager.settings.useJackett },
                    set: { settingsManager.updateSetting(\.useJackett, value: $0) }
                ))
                .toggleStyle(CheckboxToggleStyle())

                if settingsManager.settings.useJackett {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(loc.currentLanguage == "ru" ? "Локальный порт Jackett из URL (после перезапуска)" : "Jackett Host URL")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.6))

                        TextField("http://127.0.0.1:9117", text: Binding(
                            get: { settingsManager.settings.jackettHost },
                            set: { settingsManager.updateSetting(\.jackettHost, value: $0) }
                        ))
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .font(.system(size: 12))
                    }
                    .padding(.top, 4)
                }
            }
            .padding(16)
            .background(Color.white.opacity(0.04))
            .cornerRadius(12)



            // Jackett Indexers
            if settingsManager.settings.useJackett {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(loc.currentLanguage == "ru" ? "Активные индексаторы Jackett" : "Active Jackett Indexers")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white.opacity(0.4))
                        Spacer()
                        Button(action: loadIndexers) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 12))
                                .foregroundColor(.blue)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }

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
                            .foregroundColor(.white.opacity(0.5))
                    } else {
                        VStack(spacing: 6) {
                            ForEach(indexers) { indexer in
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill((indexer.configured ?? false) ? Color.green : Color.gray)
                                        .frame(width: 6, height: 6)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(indexer.name ?? "Без названия")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(.white)

                                        if let desc = indexer.description, !desc.isEmpty {
                                            Text(desc)
                                                .font(.system(size: 10))
                                                .foregroundColor(.white.opacity(0.5))
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    Text((indexer.configured ?? false) ? (loc.currentLanguage == "ru" ? "Активен" : "Active") : (loc.currentLanguage == "ru" ? "Не активен" : "Inactive"))
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundColor((indexer.configured ?? false) ? Color.green : .white.opacity(0.4))
                                }
                                .padding(8)
                                .background(Color.white.opacity(0.03))
                                .cornerRadius(6)
                            }
                        }
                    }
                }
                .padding(16)
                .background(Color.white.opacity(0.04))
                .cornerRadius(12)
                .task {
                    loadIndexers()
                }
            }
        }
        .font(.system(size: 13))
    }

    @ViewBuilder
    var largeComponentsCategory: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Box 1: Services statuses
            VStack(alignment: .leading, spacing: 12) {
                Text("Статус служб")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white.opacity(0.4))

                ForEach(serviceManager.services) { service in
                    let status = serviceManager.statuses[service.id] ?? .stopped
                    HStack {
                        Text(service.name)
                            .foregroundColor(.white.opacity(0.8))
                        Spacer()
                        HStack(spacing: 6) {
                            Circle()
                                .fill(status.isRunning ? Color.green : Color.red)
                                .frame(width: 6, height: 6)
                            Text(loc.tr(status.rawValue.lowercased()))
                                .foregroundColor(status.isRunning ? .green : .white.opacity(0.5))
                        }
                    }
                    .padding(.vertical, 2)
                }

                Divider()
                    .background(Color.white.opacity(0.08))

                HStack {
                    Text(loc.tr("mac_ip"))
                        .foregroundColor(.white.opacity(0.8))
                    Spacer()
                    Text(NetworkUtils.getLocalIPAddress())
                        .foregroundColor(.white)
                        .textSelection(.enabled)
                }
            }
            .padding(16)
            .background(Color.white.opacity(0.04))
            .cornerRadius(12)

            // Box 2: Logs
            VStack(alignment: .leading, spacing: 10) {
                Text("Логирование и отладка")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white.opacity(0.4))
                    .padding(.bottom, 2)

                ForEach(serviceManager.services) { service in
                    Button(action: { selectedLogServiceId = service.id }) {
                        HStack {
                            Text("\(service.name) - Лог работы")
                                .foregroundColor(.blue)
                            Spacer()
                            Image(systemName: "terminal")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.4))
                        }
                        .padding(10)
                        .background(Color.white.opacity(0.03))
                        .cornerRadius(6)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(16)
            .background(Color.white.opacity(0.04))
            .cornerRadius(12)
        }
        .font(.system(size: 13))
    }

    @ViewBuilder
    var largeExternalCategory: some View {
        VStack(alignment: .leading, spacing: 20) {
            Button("Разрешить запрос подключения Android на 60 секунд") {
                ConfigServer.shared.beginPairing()
                AppStateManager.shared.showHUD(message: "Запустите поиск Orivo на Android", isSuccess: true)
            }
            // Box 1: Toggle
            VStack(alignment: .leading, spacing: 12) {
                Text(loc.currentLanguage == "ru" ? "Использование внешних серверов" : "Use External Servers")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white.opacity(0.4))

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

                Text(loc.currentLanguage == "ru"
                    ? "При включении локальные службы Jackett и TorrServer будут полностью остановлены для экономии ресурсов."
                    : "When enabled, local Jackett and TorrServer services will be stopped to save system resources.")
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.5))
            }
            .padding(16)
            .background(Color.white.opacity(0.04))
            .cornerRadius(12)

            if settingsManager.settings.useExternalServers {
                // Box 2: Configuration inputs
                VStack(alignment: .leading, spacing: 14) {
                    Text(loc.currentLanguage == "ru" ? "Настройка подключения" : "Connection Configuration")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white.opacity(0.4))
                        .padding(.bottom, 2)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(loc.currentLanguage == "ru" ? "Адрес внешнего веб-сервиса Lampa (опционально)" : "External Lampa Web URL (Optional)")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.6))
                        TextField("Например, http://lampa.mx или локальный адрес сервера", text: Binding(
                            get: { settingsManager.settings.externalLampaURL },
                            set: { settingsManager.updateSetting(\.externalLampaURL, value: $0) }
                        ))
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .font(.system(size: 12))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(loc.currentLanguage == "ru" ? "Адрес внешнего TorrServer" : "External TorrServer URL")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.6))
                        TextField("http://192.168.1.100:8090", text: Binding(
                            get: { settingsManager.settings.externalTorrServerHost },
                            set: { settingsManager.updateSetting(\.externalTorrServerHost, value: $0) }
                        ))
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .font(.system(size: 12))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(loc.currentLanguage == "ru" ? "Адрес внешнего Jackett" : "External Jackett URL")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.6))
                        TextField("http://192.168.1.100:9117", text: Binding(
                            get: { settingsManager.settings.externalJackettHost },
                            set: { settingsManager.updateSetting(\.externalJackettHost, value: $0) }
                        ))
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .font(.system(size: 12))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(loc.currentLanguage == "ru" ? "API-ключ внешнего Jackett" : "External Jackett API Key")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.6))
                        TextField("Введите API-ключ", text: Binding(
                            get: { settingsManager.settings.externalJackettApiKey },
                            set: { settingsManager.updateSetting(\.externalJackettApiKey, value: $0) }
                        ))
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .font(.system(size: 12))
                    }
                }
                .padding(16)
                .background(Color.white.opacity(0.04))
                .cornerRadius(12)
            }
        }
        .font(.system(size: 13))
    }

    // MARK: - Synchronization Category
}

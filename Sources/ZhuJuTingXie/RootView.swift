import SwiftUI
import AppKit

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("sidebarCollapsed") private var sidebarCollapsed = false

    var body: some View {
        ZStack {
            FrostedGlassBackground()
                .ignoresSafeArea()
                .allowsHitTesting(false)

            LinearGradient(
                colors: [ZColor.windowVeilTop, ZColor.windowVeilBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            HStack(spacing: 0) {
                SidebarView(isCollapsed: $sidebarCollapsed)
                    .frame(width: sidebarCollapsed ? 58 : 236)
                    .frame(maxHeight: .infinity)
                    .background(ZColor.sidebarWash)
                    .overlay(alignment: .trailing) {
                        Rectangle()
                            .fill(ZColor.subtleBorder.opacity(0.75))
                            .frame(width: 1)
                    }
                    .animation(.easeInOut(duration: 0.22), value: sidebarCollapsed)


                if model.showSettings {
                    SettingsView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                } else {
                    tabbedContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .ignoresSafeArea(.container, edges: .top)

            WindowChromeConfigurator()
                .frame(width: 0, height: 0)
        }
        .background(Color.clear)
        .tint(ZColor.accent)
        .alert(item: $model.alert) { item in
            Alert(
                title: Text(item.title),
                message: Text(item.message),
                dismissButton: .default(Text("OK"))
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            model.prepareForTermination()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                model.flushSave()
            }
        }
    }

    private var tabbedContent: some View {
        VStack(spacing: 0) {
            MainTabBar(
                selection: Binding(
                    get: { model.mainTab },
                    set: { newTab in
                        model.mainTab = newTab
                    }
                ),
                historyCount: model.projects.count
            )
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 34)
            .padding(.top, 28)
            .padding(.bottom, 2)

            Group {
                switch model.mainTab {
                case .overview:
                    OverviewView(projects: model.projects, statisticsStartDate: model.statisticsStartDate)
                        .transition(.opacity)
                case .dictation:
                    dictationContent
                        .transition(.opacity)
                case .history:
                    HistoryView()
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var dictationContent: some View {
        if let project = model.selectedProject {
            switch project.phase {
            case .ready:
                PracticeView(projectID: project.id)
                    .id(project.id)
                    .transition(.opacity)
            case .processing, .failed, .cancelled:
                ProcessingView(projectID: project.id)
                    .id(project.id)
                    .transition(.opacity)
            }
        } else {
            EmptyLibraryView()
                .transition(.opacity)
        }
    }
}

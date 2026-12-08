#if os(macOS)
    import AppIntents
    import Foundation
    import SwiftUI
    import WidgetKit

    /// Compiled only in the isolated PoC target. Not embedded in the release app.
    struct OpenWorktimePoCIntent: AppIntent {
        static var title: LocalizedStringResource {
            "SchneeWorktimeを開く（PoC）"
        }

        static var openAppWhenRun: Bool {
            true
        }

        func perform() async throws -> some IntentResult {
            // A launch request only. No DB, clock, notification or attendance action.
            .result()
        }
    }

    struct WorktimePoCEntry: TimelineEntry {
        let date: Date
        let completedSeconds: Int64?
    }

    /// Only fixed synthetic data; never opens the app's database or an App Group.
    struct WorktimePoCProvider: TimelineProvider {
        func placeholder(in _: Context) -> WorktimePoCEntry {
            WorktimePoCEntry(date: Date(), completedSeconds: nil)
        }

        func getSnapshot(in context: Context, completion: @escaping (WorktimePoCEntry) -> Void) {
            completion(WorktimePoCEntry(date: Date(), completedSeconds: context.isPreview ? 3600 : nil))
        }

        func getTimeline(in _: Context, completion: @escaping (Timeline<WorktimePoCEntry>) -> Void) {
            let now = Date()
            // Real widget transport is not enabled. No previous attendance is retained.
            completion(Timeline(entries: [WorktimePoCEntry(date: now, completedSeconds: nil)], policy: .never))
        }
    }

    struct WorktimePoCWidget: Widget {
        var body: some WidgetConfiguration {
            StaticConfiguration(kind: "SchneeWorktime.SystemIntegrationPoC", provider: WorktimePoCProvider()) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    Text("SchneeWorktime")
                    Text("検証用").font(.caption)
                    if let seconds = entry.completedSeconds {
                        Text("サンプル：\(seconds / 60)分")
                            .privacySensitive()
                    } else {
                        Text("未確認")
                    }
                }
                .containerBackground(for: .widget) { Color.clear }
            }
            .configurationDisplayName("SchneeWorktime PoC")
            .description("実データを参照しないコンパイル検証用Widget")
            .supportedFamilies([.systemSmall])
        }
    }
#endif

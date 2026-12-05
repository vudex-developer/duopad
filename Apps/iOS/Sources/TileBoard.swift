import SwiftUI
import DuoPadKit

/// The status half of the tabletop posture: what the Mac is doing right now.
struct TileBoard: View {
    @EnvironmentObject private var model: AppModel
    var compact = false

    var body: some View {
        let layout = compact ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
        layout {
            if compact {
                appTile
                musicTile
                timerTile
            } else {
                HStack(spacing: 10) {
                    appTile
                    timerTile
                }
                musicTile
            }
        }
    }

    private var appTile: some View {
        Tile(symbol: "macwindow", label: "현재 앱") {
            Text(model.tiles.frontApp?.name ?? "—")
                .font(compact ? .headline : .title2.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }

    private var musicTile: some View {
        Tile(symbol: model.tiles.nowPlaying?.isPlaying == true ? "waveform" : "music.note", label: "재생 중") {
            if let song = model.tiles.nowPlaying {
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(compact ? .headline : .title3.weight(.semibold)).lineLimit(1)
                    Text(song.artist).font(.subheadline).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
            } else {
                Text("재생 중인 곡 없음").font(.subheadline).foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    private var timerTile: some View {
        Tile(symbol: "timer", label: "타이머") {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(ClockFormat.string(seconds: model.timerSeconds(at: context.date)))
                    .font(.system(size: compact ? 22 : 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(model.tiles.timer.isRunning ? Color.green : .white)
            }
        }
        .onTapGesture { model.timer(.toggle) }
        .onLongPressGesture { model.timer(.reset) }
        .accessibilityHint("탭하면 시작 또는 일시정지, 길게 누르면 초기화")
    }
}

private struct Tile<Content: View>: View {
    let symbol: String
    let label: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(label, systemImage: symbol)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.55))
            content.foregroundStyle(.white)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(Rectangle())
    }
}

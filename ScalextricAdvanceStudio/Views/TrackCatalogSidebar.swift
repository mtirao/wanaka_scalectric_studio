import SwiftUI
import TrackEngine

/// Left sidebar listing Scalextric Advance pieces by category with one-click snapping and ghost preview.
struct TrackCatalogSidebar: View {
    @Bindable var store: StudioStore
    @State private var searchText: String = ""

    var body: some View {
        List {
            Section("Placement Options") {
                Picker("Curve / Switch Direction", selection: $store.flipNewPieces) {
                    Text("Right (CW)").tag(false)
                    Text("Left (CCW)").tag(true)
                }
                .pickerStyle(.segmented)

                Toggle("Ghost Next Piece", isOn: $store.showGhostPreview)
                Toggle("Show Room Footprint", isOn: $store.showRoomBounds)
            }

            ForEach(TrackCategory.allCases) { category in
                let pieces = filteredPieces(in: category)
                if !pieces.isEmpty {
                    Section(category.rawValue) {
                        ForEach(pieces) { kind in
                            catalogRow(for: kind)
                        }
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "Filter Advance pieces…")
        .navigationTitle("SCX Advance")
    }

    private func filteredPieces(in category: TrackCategory) -> [TrackPieceKind] {
        TrackPieceKind.allCases.filter { kind in
            guard kind.category == category else { return false }
            if searchText.isEmpty { return true }
            return kind.displayName.localizedCaseInsensitiveContains(searchText)
                || kind.catalogRef.localizedCaseInsensitiveContains(searchText)
                || kind.shortCode.localizedCaseInsensitiveContains(searchText)
        }
    }

    private func catalogRow(for kind: TrackPieceKind) -> some View {
        HStack(spacing: 10) {
            pieceBadge(kind)

            VStack(alignment: .leading, spacing: 2) {
                Text(kind.displayName)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(kind.specSummary)
                    Text("•")
                    Text(kind.catalogRef)
                }
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            Button {
                store.appendPiece(kind)
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
            .help("Snap \(kind.displayName) to end of track")
        }
        .contentShape(Rectangle())
        .onTapGesture {
            store.appendPiece(kind)
        }
        #if os(macOS)
        .onHover { hovering in
            if hovering {
                store.activeCatalogKind = kind
            }
        }
        #endif
    }

    private func pieceBadge(_ kind: TrackPieceKind) -> some View {
        let color: Color = {
            switch kind.category {
            case .straights: return .gray
            case .curves: return .red
            case .digital:
                return kind == .bluetoothTrack ? .blue : .orange
            case .pitLane: return .yellow
            case .elevation: return .teal
            }
        }()

        return Text(kind.shortCode)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(.white)
            .frame(width: 44, height: 28)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 6))
    }
}

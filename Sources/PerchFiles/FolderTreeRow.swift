import SwiftUI

struct FolderTreeRow: View {
    let place: Place
    let model: BrowserModel
    let showHidden: Bool
    var usesAccent = true
    let navigate: (URL) -> Void
    let workspace: BrowserWorkspace
    var removeFavorite: (() -> Void)? = nil
    var depth = 0

    @ViewState private var expanded = false
    @ViewState private var children: [Place]?
    @ViewState private var error: String?

    private struct LoadRequest: Equatable {
        let expanded: Bool
        let showHidden: Bool
        let contentsID: UUID?
    }

    var body: some View {
        // Keep the rows flat in the sidebar's native outline view. Its disclosure layout
        // can reenter SwiftUI while the list updates its selected directory.
        Group {
            folderRow
            if expanded { childRows }
        }
    }

    private var folderRow: some View {
        HStack(spacing: 4) {
            Button {
                expanded.toggle()
            } label: {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 14, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(expanded ? "收起\(place.name)" : "展开\(place.name)")
            .help(expanded ? "收起子文件夹" : "展开子文件夹")

            Button {
                navigate(place.url)
            } label: {
                SidebarItemLabel(title: place.name, symbol: place.symbol, usesAccent: usesAccent)
                    .fontWeight(place.id == model.directory.path ? .semibold : .regular)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(place.url.path)
            .modifier(DirectoryDrop(directory: place.url, workspace: workspace))
        }
        .padding(.leading, indentation)
        .tag(place.id)
        .contextMenu {
            if let removeFavorite {
                Button("取消收藏", action: removeFavorite)
            }
        }
        .task(id: LoadRequest(expanded: expanded, showHidden: showHidden,
                              contentsID: place.id == model.directory.path ? model.contentsID : nil)) {
            guard expanded else { return }
            error = nil
            let url = place.url
            let worker = Task.detached(priority: .userInitiated) { try FileSystem.subfolders(url, showHidden: showHidden) }
            let outcome = await withTaskCancellationHandler {
                await worker.result
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled else { return }
            switch outcome {
            case .success(let folders):
                children = folders
            case .failure(let failure):
                error = failure.localizedDescription
            }
        }
    }

    private var indentation: CGFloat { CGFloat(depth) * 12 }

    @ViewBuilder private var childRows: some View {
        if let error {
            Label("无法读取子文件夹", systemImage: "exclamationmark.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.leading, indentation + 18)
                .selectionDisabled()
                .help(error)
        } else if let children {
            if children.isEmpty {
                Text("无子文件夹")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, indentation + 18)
                    .selectionDisabled()
            } else {
                ForEach(children) { child in
                    FolderTreeRow(place: child, model: model, showHidden: showHidden,
                                  navigate: navigate, workspace: workspace, depth: depth + 1)
                }
            }
        } else {
            ProgressView().controlSize(.mini)
                .padding(.leading, indentation + 18)
                .selectionDisabled()
                .accessibilityLabel("正在读取子文件夹")
        }
    }
}

struct SidebarItemLabel: View {
    let title: String
    let symbol: String
    var usesAccent = true

    var body: some View {
        Label {
            Text(title)
                .lineLimit(1)
                .truncationMode(.middle)
        } icon: {
            Image(systemName: symbol)
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(usesAccent ? Color(nsColor: .systemBlue) : Color.secondary)
        }
    }
}

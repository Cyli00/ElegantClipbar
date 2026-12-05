import AppKit
import SwiftUI

struct PreviewView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            if let record = state.previewRecord {
                HStack(spacing: 8) {
                    Label(record.kind.title, systemImage: record.kind.symbol)
                    Spacer(minLength: 0)
                    Text(ByteCountFormatter.string(fromByteCount: Int64(record.byteCount), countStyle: .file))
                        .foregroundStyle(.secondary)
                }
                .font(PanelStyle.caption)
                .padding(12)

                if let payload = state.previewPayload {
                    preview(payload, recordID: record.id)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                HStack {
                    Button(L10n.text("粘贴", "Paste")) { state.paste(record) }
                        .disabled(state.isPasting || state.previewPayload == nil)
                    Button(L10n.text("复制", "Copy")) { state.paste(record, copyOnly: true) }
                        .disabled(state.isPasting || state.previewPayload == nil)
                    Spacer(minLength: 4)
                    Text(record.source?.name ?? "")
                        .font(PanelStyle.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .controlSize(.small)
                .padding(12)
            }
        }
    }

    @ViewBuilder private func preview(_ payload: ClipboardPayload, recordID: UUID) -> some View {
        switch payload.kind {
        case .image:
            AsyncImagePreview(recordID: recordID, payload: payload)
        case .file:
            FilePreviewList(recordID: recordID, urls: fileURLs(payload))
        default:
            NativeTextPreview(recordID: recordID, payload: payload)
                .padding(.horizontal, PanelStyle.padding)
        }
    }

    private func fileURLs(_ payload: ClipboardPayload) -> [URL] {
        payload.items.compactMap { item in
            item.representations[NSPasteboard.PasteboardType.fileURL.rawValue]
                .flatMap { String(data: $0, encoding: .utf8) }.flatMap { URL(string: $0) }
        }
    }
}

private struct AsyncImagePreview: View {
    let recordID: UUID
    let payload: ClipboardPayload
    @State private var image: NSImage?
    @State private var finished = false

    var body: some View {
        ScrollView {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(maxWidth: image.size.width, maxHeight: image.size.height)
                    .frame(maxWidth: .infinity)
                    .padding(12)
                    .accessibilityLabel(L10n.text("剪贴板图片预览", "Clipboard image preview"))
            } else if finished {
                Text(L10n.text("无法预览这张图片。", "This image cannot be previewed.")).padding()
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(24)
            }
        }
        .task(id: recordID) {
            image = nil
            finished = false
            let sourcePayload = payload
            let rendered = await Task.detached(priority: .userInitiated) {
                sourcePayload.imageThumbnail(fitting: CGSize(width: 1_024, height: 1_024))
            }.value
            guard !Task.isCancelled else { return }
            if let rendered {
                image = NSImage(cgImage: rendered, size: NSSize(width: CGFloat(rendered.width) / 2,
                                                                height: CGFloat(rendered.height) / 2))
            }
            finished = true
        }
    }
}

private struct FilePreviewList: View {
    let recordID: UUID
    let urls: [URL]
    @State private var availability: [String: Bool] = [:]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(urls, id: \.absoluteString) { url in
                    VStack(alignment: .leading, spacing: 6) {
                        Label(url.lastPathComponent, systemImage: "doc")
                            .font(.system(size: 13)).textSelection(.enabled)
                        Text(url.path).font(PanelStyle.caption).foregroundStyle(.secondary)
                            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        if availability[url.path] == true {
                            Button(L10n.text("在 Finder 中显示", "Show in Finder")) {
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            }.controlSize(.small)
                        } else if availability[url.path] == false {
                            Label(L10n.text("原文件已移动或删除", "File moved or deleted"), systemImage: "exclamationmark.triangle")
                                .font(PanelStyle.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(12)
        }
        .task(id: recordID) {
            let paths = urls.map(\.path)
            let checked = await Task.detached(priority: .userInitiated) {
                var result: [String: Bool] = [:]
                result.reserveCapacity(paths.count)
                for path in paths {
                    result[path] = FileManager.default.fileExists(atPath: path)
                }
                return result
            }.value
            guard !Task.isCancelled else { return }
            availability = checked
        }
    }
}

private struct NativeTextPreview: NSViewRepresentable {
    let recordID: UUID
    let payload: ClipboardPayload

    final class Coordinator {
        var lastRecordID: UUID?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        let text = NSTextView()
        text.isEditable = false
        text.isSelectable = true
        text.drawsBackground = false
        text.isRichText = true
        text.textColor = .labelColor
        text.textContainerInset = NSSize(width: 4, height: 8)
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.textContainer?.containerSize = NSSize(width: 320, height: CGFloat.greatestFiniteMagnitude)
        scroll.documentView = text
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let text = scroll.documentView as? NSTextView else { return }
        guard context.coordinator.lastRecordID != recordID else { return }
        context.coordinator.lastRecordID = recordID
        let rtf = payload.items.first?.representations[NSPasteboard.PasteboardType.rtf.rawValue]
        if let rtf, let attributed = NSAttributedString(rtf: rtf, documentAttributes: nil) {
            text.textStorage?.setAttributedString(Self.adaptingDarkMode(attributed))
        } else {
            text.textStorage?.setAttributedString(NSAttributedString(string: payload.plainText, attributes: [
                .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor
            ]))
        }
        text.setAccessibilityLabel(L10n.text("剪贴板内容预览", "Clipboard content preview"))
    }

    private static func adaptingDarkMode(_ attributed: NSAttributedString) -> NSAttributedString {
        let mutable = NSMutableAttributedString(attributedString: attributed)
        let fullRange = NSRange(location: 0, length: mutable.length)
        mutable.enumerateAttributes(in: fullRange, options: []) { attributes, range, _ in
            guard attributes[.backgroundColor] == nil else { return }
            guard let color = attributes[.foregroundColor] as? NSColor else {
                mutable.addAttribute(.foregroundColor, value: NSColor.labelColor, range: range)
                return
            }
            if let rgb = color.usingColorSpace(.sRGB),
               rgb.alphaComponent > 0.9,
               max(rgb.redComponent, rgb.greenComponent, rgb.blueComponent) < 0.15 {
                mutable.addAttribute(.foregroundColor, value: NSColor.labelColor, range: range)
            }
        }
        return mutable
    }
}

import SwiftUI
import PhotosUI
import UIKit
import AssetCatalogKit

struct RenditionDetailView: View {
    let rendition: Rendition
    let catalog: AssetCatalog
    let fileURL: URL

    @Environment(\.dismiss) private var dismiss
    @State private var photoItem: PhotosPickerItem?
    @State private var isWorking = false
    @State private var exportURL: URL?
    @State private var colorValue: UIColor?
    @State private var toast: String?
    @State private var confirmDelete = false

    private var isEditable: Bool { rendition.isEditable }

    var body: some View {
        NavigationStack {
            ZStack {
                AuroraBackground()
                ScrollView {
                    VStack(spacing: 14) {
                        previewCard
                        infoGrid
                        technicalCard
                        Color.clear.frame(height: 92)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle(rendition.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) { actionBar }
            .overlay { if isWorking { workingOverlay } }
            .toast($toast)
            .alert("删除这个资源？", isPresented: $confirmDelete) {
                Button("删除", role: .destructive) { performDelete() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将从 .car 文件中移除「\(rendition.name)」，此操作会直接写入文件。")
            }
            .onAppear(perform: prepareExport)
            .task {
                guard rendition.type == .color else { return }
                CatalogService.shared.color(for: rendition) { colorValue = $0 }
            }
            .onChange(of: photoItem) { item in
                guard let item else { return }
                loadPickedPhoto(item)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: Preview

    private var previewCard: some View {
        ZStack {
            Checkerboard(square: 12)
            RenditionThumbnail(rendition: rendition, maxPixel: 1600)
                .padding(22)
        }
        .frame(height: 288)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(.white.opacity(0.10), lineWidth: 0.8)
        )
    }

    // MARK: Info

    private var displayColor: UIColor? { colorValue }

    private var infoGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            InfoTile(title: "类型", value: rendition.type.title, symbol: rendition.type.symbolName)
            InfoTile(title: "像素尺寸", value: Format.size(rendition.pixelSize), symbol: "aspectratio")
            InfoTile(title: "缩放", value: rendition.scaleDescription, symbol: "1.magnifyingglass")
            InfoTile(title: "设备", value: rendition.idiom, symbol: "iphone")
            InfoTile(title: "外观", value: rendition.appearance, symbol: "circle.lefthalf.filled")
            InfoTile(title: "色域", value: rendition.gamut, symbol: "paintpalette")
            InfoTile(title: "数据大小", value: Format.bytes(rendition.byteSize), symbol: "internaldrive")
            InfoTile(title: "元素 / 部件", value: "\(rendition.element) / \(rendition.part)", symbol: "number")
        }
    }

    private var technicalCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitleRow(title: "详细信息", systemImage: "list.bullet.rectangle")
            VStack(spacing: 0) {
                detailRow("资源名称", rendition.name)
                Divider().overlay(Color.white.opacity(0.08))
                detailRow("标识键", rendition.identity)
                Divider().overlay(Color.white.opacity(0.08))
                detailRow("可编辑", isEditable ? "支持替换图片" : "只读（\(rendition.type.title)）")
                if let color = displayColor {
                    Divider().overlay(Color.white.opacity(0.08))
                    HStack {
                        Text("颜色")
                            .font(.system(size: 13, design: .rounded))
                            .foregroundStyle(.white.opacity(0.5))
                        Spacer()
                        Circle().fill(Color(uiColor: color)).frame(width: 14, height: 14)
                            .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.6))
                        Text(color.hexString)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    .padding(.vertical, 9)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .glassPanel(cornerRadius: 18)
            .cardStroke(18)
        }
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .font(.system(size: 13, design: .rounded))
                .foregroundStyle(.white.opacity(0.5))
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.82))
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .truncationMode(.middle)
        }
        .padding(.vertical, 9)
    }

    // MARK: Actions

    private var actionBar: some View {
        HStack(spacing: 10) {
            if isEditable {
                PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
                    Label("替换图片", systemImage: "photo.badge.arrow.down")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Theme.accentGradient, in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    UIPasteboard.general.string = rendition.name
                    toast = "已复制名称"
                } label: {
                    Label("复制名称", systemImage: "doc.on.doc")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .glassControl(cornerRadius: 23)
                }
                .buttonStyle(.plain)
            }

            if let exportURL {
                ShareLink(item: exportURL) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 46, height: 46)
                        .glassControl(cornerRadius: 23)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.3))
                        .frame(width: 46, height: 46)
                        .glassControl(cornerRadius: 23)
                }
                .buttonStyle(.plain)
                .disabled(true)
            }

            Button {
                confirmDelete = true
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(red: 1, green: 0.45, blue: 0.45))
                    .frame(width: 46, height: 46)
                    .glassControl(cornerRadius: 23)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var workingOverlay: some View {
        ZStack {
            Color.black.opacity(0.42).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView().tint(.white)
                Text("正在写入 .car…")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .padding(24)
            .glassPanel(cornerRadius: 20)
        }
    }

    // MARK: Work

    private func loadPickedPhoto(_ item: PhotosPickerItem) {
        isWorking = true
        Task { @MainActor in
            defer { photoItem = nil }
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                isWorking = false
                toast = "无法读取所选图片"
                return
            }
            replace(with: image)
        }
    }

    private func replace(with image: UIImage) {
        isWorking = true
        CatalogService.shared.replace(rendition, in: catalog, fileURL: fileURL, with: image) { result in
            isWorking = false
            switch result {
            case .success:
                toast = "已替换并保存"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { dismiss() }
            case .failure(let error):
                toast = "替换失败：\(error.localizedDescription)"
            }
        }
    }

    private func performDelete() {
        isWorking = true
        CatalogService.shared.remove(rendition, from: catalog, fileURL: fileURL) { result in
            isWorking = false
            switch result {
            case .success:
                toast = "已删除"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { dismiss() }
            case .failure(let error):
                toast = "删除失败：\(error.localizedDescription)"
            }
        }
    }

    private func prepareExport() {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
        if let image = rendition.image, rendition.type != .color {
            if case .success(let url) = CatalogService.shared.writePNG(for: rendition, to: directory) {
                exportURL = url
                return
            }
        }
        if let data = rendition.cuiRend.srcData, !data.isEmpty {
            let ext: String
            switch rendition.type {
            case .pdf: ext = "pdf"
            case .svg: ext = "svg"
            case .rawData: ext = "dat"
            default: ext = "bin"
            }
            let url = directory.appendingPathComponent(rendition.name.isEmpty ? "rendition" : rendition.name)
                .appendingPathExtension(ext)
            if (try? data.write(to: url)) != nil {
                exportURL = url
            }
        }
    }
}

struct InfoTile: View {
    let title: String
    let value: String
    var symbol: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.accent.opacity(0.9))
                }
                Text(title)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
            }
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.07), lineWidth: 0.7)
        )
    }
}

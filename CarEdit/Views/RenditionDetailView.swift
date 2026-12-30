import SwiftUI
import PhotosUI
import UIKit
import AssetCatalogKit

struct RenditionDetailView: View {
    let rendition: Rendition
    let catalog: AssetCatalog
    let fileURL: URL
    var onChanged: (() -> Void)? = nil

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
                        if rendition.type == .icon {
                            AppearanceVariantCard(rendition: rendition, catalog: catalog) { variant, image, applyToAll in
                                addAppearanceVariant(variant, with: image, applyToAll: applyToAll)
                            }
                        }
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
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(L("完成")) { dismiss() }
                }
            }
            .overlay(alignment: .bottom) { actionBar }
            .overlay {
                if confirmDelete { deleteConfirmOverlay }
            }
            .overlay {
                if isWorking { workingOverlay }
            }
            .animation(.easeInOut(duration: 0.18), value: confirmDelete)
            .toast($toast)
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
                .strokeBorder(Theme.cardStroke, lineWidth: 0.8)
        )
    }

    // MARK: Info

    private var displayColor: UIColor? { colorValue }

    private var infoGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            InfoTile(title: L("类型"), value: rendition.type.title, symbol: rendition.type.symbolName)
            InfoTile(title: L("像素尺寸"), value: Format.size(rendition.pixelSize), symbol: "aspectratio")
            InfoTile(title: L("缩放"), value: rendition.scaleDescription, symbol: "1.magnifyingglass")
            InfoTile(title: L("设备"), value: rendition.idiom, symbol: "iphone")
            InfoTile(title: L("外观"), value: rendition.appearance, symbol: "circle.lefthalf.filled")
            InfoTile(title: L("色域"), value: rendition.gamut, symbol: "paintpalette")
            InfoTile(title: L("数据大小"), value: Format.bytes(rendition.byteSize), symbol: "internaldrive")
            InfoTile(title: L("元素 / 部件"), value: "\(rendition.element) / \(rendition.part)", symbol: "number")
        }
    }

    private var technicalCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitleRow(title: L("详细信息"), systemImage: "list.bullet.rectangle")
            VStack(spacing: 0) {
                detailRow(L("资源名称"), rendition.name)
                Divider().overlay(Theme.hairline)
                detailRow(L("标识键"), rendition.storageKey)
                Divider().overlay(Theme.hairline)
                detailRow(L("可编辑"), isEditable ? L("支持替换图片") : String(format: L("只读（%@）"), "\(rendition.type.title)"))
                if let color = displayColor {
                    Divider().overlay(Theme.hairline)
                    HStack {
                        Text(L("颜色"))
                            .font(.system(size: 13, design: .rounded))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Circle().fill(Color(uiColor: color)).frame(width: 14, height: 14)
                            .overlay(Circle().strokeBorder(Theme.cardStroke, lineWidth: 0.6))
                        Text(color.hexString)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.textPrimary)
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
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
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
                    Label(L("替换图片"), systemImage: "photo.badge.arrow.down")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Theme.accentGradient, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    UIPasteboard.general.string = rendition.name
                    toast = L("已复制名称")
                } label: {
                    Label(L("复制名称"), systemImage: "doc.on.doc")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .glassControl(cornerRadius: 23)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            Button {
                shareNow()
            } label: {
                Label(L("分享"), systemImage: "square.and.arrow.up")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 14)
                    .frame(height: 46)
                    .glassControl(cornerRadius: 23)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            Button {
                confirmDelete = true
            } label: {
                Label(L("删除"), systemImage: "trash")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.danger)
                    .padding(.horizontal, 14)
                    .frame(height: 46)
                    .glassControl(cornerRadius: 23)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var workingOverlay: some View {
        ZStack {
            Color.black.opacity(0.42).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView().tint(Theme.textSecondary)
                Text(L("正在写入 .car…"))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(24)
            .glassPanel(cornerRadius: 20)
        }
    }

    /// In-view confirmation instead of `.alert`: system alerts are one of the
    /// presentations that silently do nothing in some sideloaded setups.
    private var deleteConfirmOverlay: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture { confirmDelete = false }

            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Color.red.opacity(0.16))
                        .frame(width: 58, height: 58)
                    Image(systemName: "trash")
                        .font(.system(size: 23, weight: .semibold))
                        .foregroundStyle(Color(red: 1, green: 0.45, blue: 0.45))
                }

                Text(L("删除这个资源？"))
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)

                Text(String(format: L("将从 .car 文件中移除「%@」，此操作会直接写入文件，无法撤销。"), "\(rendition.name)"))
                    .font(.system(size: 12.5, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)

                HStack(spacing: 10) {
                    Button {
                        confirmDelete = false
                    } label: {
                        Text(L("取消"))
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .glassControl(cornerRadius: 22)
                    }
                    .buttonStyle(.plain)

                    Button {
                        confirmDelete = false
                        performDelete()
                    } label: {
                        Text(L("删除"))
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(Color(red: 0.86, green: 0.26, blue: 0.30), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
            .padding(20)
            .dialogPanel(cornerRadius: 26)
            .padding(.horizontal, 34)
        }
        .transition(.opacity)
    }

    // MARK: Work

    private func loadPickedPhoto(_ item: PhotosPickerItem) {
        isWorking = true
        Task { @MainActor in
            defer { photoItem = nil }
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                isWorking = false
                toast = L("无法读取所选图片")
                return
            }
            replace(with: image)
        }
    }

    private func addAppearanceVariant(_ variant: AppearanceVariant, with image: UIImage, applyToAll: Bool = false) {
        isWorking = true
        if applyToAll {
            CatalogService.shared.addAppearanceVariantToAsset(of: rendition, variant: variant, in: catalog,
                                                             fileURL: fileURL, with: image) { result in
                isWorking = false
                switch result {
                case .success(let count):
                    onChanged?()
                    toast = count > 1 ? String(format: L("已为 %@ 个尺寸添加%@图标"), "\(count)", "\(variant.title)") : String(format: L("已添加%@图标"), "\(variant.title)")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { dismiss() }
                case .failure(let error):
                    toast = String(format: L("添加失败：%@"), "\(error.localizedDescription)")
                }
            }
            return
        }

        isWorking = true
        CatalogService.shared.addAppearanceVariant(of: rendition, variant: variant, in: catalog,
                                                   fileURL: fileURL, with: image) { result in
            isWorking = false
            switch result {
            case .success:
                onChanged?()
                toast = String(format: L("已添加%@图标"), "\(variant.title)")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { dismiss() }
            case .failure(let error):
                toast = String(format: L("添加失败：%@"), "\(error.localizedDescription)")
            }
        }
    }

    private func replace(with image: UIImage) {
        isWorking = true
        CatalogService.shared.replace(rendition, in: catalog, fileURL: fileURL, with: image) { result in
            isWorking = false
            switch result {
            case .success:
                onChanged?()
                toast = L("已替换并保存")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { dismiss() }
            case .failure(let error):
                toast = String(format: L("替换失败：%@"), "\(error.localizedDescription)")
            }
        }
    }

    private func performDelete() {
        isWorking = true
        CatalogService.shared.remove(rendition, from: catalog, fileURL: fileURL) { result in
            isWorking = false
            switch result {
            case .success:
                onChanged?()
                toast = L("已删除")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { dismiss() }
            case .failure(let error):
                toast = String(format: L("删除失败：%@"), "\(error.localizedDescription)")
            }
        }
    }

    private func prepareExport() {
        CatalogService.shared.exportFile(for: rendition) { url in
            exportURL = url
        }
    }

    private func shareNow() {
        if let exportURL {
            SharePresenter.present(exportURL)
            return
        }
        CatalogService.shared.exportFile(for: rendition) { url in
            if let url {
                exportURL = url
                SharePresenter.present(url)
            } else {
                toast = L("这个资源没有可导出的内容")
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
                    .foregroundStyle(Theme.textTertiary)
            }
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.cardStroke, lineWidth: 0.7)
        )
    }
}

/// iOS 18 外观变体卡片：为选中图标挑一张深色 / 着色图，或自动生成。
/// 自己管理 PhotosPicker 的选中项并对图片解码，父视图只负责把图片写进 .car。
struct AppearanceVariantCard: View {
    let rendition: Rendition
    let catalog: AssetCatalog
    let onImage: (AppearanceVariant, UIImage, Bool) -> Void

    @State private var darkPhotoItem: PhotosPickerItem?
    @State private var tintPhotoItem: PhotosPickerItem?
    @State private var notice: String?
    /// 写入同一个图标的所有尺寸条目（iPhone / iPad、各像素尺寸），而不是只写当前这一条。
    @State private var applyToAll = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitleRow(title: L("iOS 18 外观变体"), systemImage: "circle.lefthalf.filled")
            VStack(alignment: .leading, spacing: 12) {
                Text(L("深色 / 着色图标在 .car 里不是新资源，而是同一个图标名多出来的外观槽位（appearance）。添加后，主屏幕切到对应外观时会自动换用这张图。"))
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)

                row(.dark, selection: $darkPhotoItem)
                Divider().overlay(Theme.hairline)
                row(.tinted, selection: $tintPhotoItem)

                if let notice {
                    Text(notice)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.danger)
                }

                Toggle(isOn: $applyToAll) {
                    Text(L("同时写入该图标的所有尺寸 / 设备"))
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                }
                .tint(Theme.accent)

                Text(L("仅当 App 的 Info.plist 里 CFBundleIconName 指向这个图标时，系统才会读取 .car 里的外观变体；旧包通常已有该项。"))
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Theme.textTertiary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel(cornerRadius: 18)
            .cardStroke(18)
        }
        .onChange(of: darkPhotoItem) { item in
            guard let item else { return }
            handle(item, variant: .dark)
        }
        .onChange(of: tintPhotoItem) { item in
            guard let item else { return }
            handle(item, variant: .tinted)
        }
    }

    private func row(_ variant: AppearanceVariant, selection: Binding<PhotosPickerItem?>) -> some View {
        let exists = catalog.hasAppearanceVariant(variant, of: rendition)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(String(format: L("%@图标"), "\(variant.title)"))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                if exists {
                    Text(L("已添加"))
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Theme.accent.opacity(0.14), in: Capsule())
                }
                Spacer(minLength: 6)
                Text(variant.name)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            HStack(spacing: 8) {
                PhotosPicker(selection: selection, matching: .images, photoLibrary: .shared()) {
                    Label(exists ? L("换一张") : L("选择图片"), systemImage: "photo")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .glassControl(cornerRadius: 20)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    autoGenerate(variant)
                } label: {
                    Label(L("自动生成"), systemImage: "wand.and.stars")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .glassControl(cornerRadius: 20)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func handle(_ item: PhotosPickerItem, variant: AppearanceVariant) {
        notice = nil
        Task { @MainActor in
            defer {
                if variant == .dark { darkPhotoItem = nil }
                if variant == .tinted { tintPhotoItem = nil }
            }
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                notice = L("无法读取所选图片")
                return
            }
            onImage(variant, image, applyToAll)
        }
    }

    private func autoGenerate(_ variant: AppearanceVariant) {
        notice = nil
        guard let source = rendition.image else {
            notice = L("这个图标没有可用的像素数据")
            return
        }
        let generated = variant == .dark
            ? AppearanceImageFactory.autoDark(from: source)
            : AppearanceImageFactory.autoTinted(from: source)
        guard let generated else {
            notice = L("自动生成失败")
            return
        }
        onImage(variant, UIImage(cgImage: generated), applyToAll)
    }
}

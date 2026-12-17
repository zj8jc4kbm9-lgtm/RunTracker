import SwiftUI
import PhotosUI

struct ShoePhoto: View {
    let id: UUID?
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFit() }
            else { Image(systemName: "shoe.2").foregroundStyle(Color.runAccent) }
        }
        .frame(width: 60, height: 46)
        .background(image == nil ? Color.runPanel : .white, in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
        .task(id: id) {
            image = nil
            if let id { image = UIImage(contentsOfFile: ShoePictures.url(id).path) }
        }
    }
}

struct AddShoe: View {
    let existing: [RunningShoe]
    let add: (RunningShoe) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var initial = ""
    @State private var search = false
    @State private var picker: PhotosPickerItem?
    @State private var photo: Data?
    @State private var remote: URL?
    @State private var loading = false
    @State private var message: String?
    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var km: Double { initial.isEmpty ? 0 : (Double(initial.replacingOccurrences(of: ",", with: ".")) ?? -1) }
    private var duplicate: Bool { existing.contains { $0.name.localizedCaseInsensitiveCompare(clean) == .orderedSame } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { search = true } label: { Label("Найти модель", systemImage: "magnifyingglass") }
                    TextField("Бренд и модель", text: $name).autocorrectionDisabled()
                    if duplicate { Text("Такая пара уже есть. Добавь к названию цвет или номер.").foregroundStyle(.secondary) }
                    if clean.count > 100 { Text("Сократи название до 100 символов.") }
                    TextField("Начальный пробег, км", text: $initial).keyboardType(.decimalPad)
                    if !(0...100000).contains(km) { Text("Введи пробег от 0 до 100 000 км.").foregroundStyle(.red) }
                } footer: { Text("Можно ввести модель вручную. Укажи только километры, которых ещё нет в истории.") }
                Section("Фотография") {
                    if loading { ProgressView() }
                    if let photo, let image = UIImage(data: photo) {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 175).listRowBackground(Color.white)
                    }
                    PhotosPicker(selection: $picker, matching: .images) {
                        Label("Выбрать из Фото", systemImage: "photo")
                    }
                    if photo != nil {
                        Button("Убрать фото", role: .destructive) { photo = nil; remote = nil; picker = nil }
                    }
                    if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("Новая пара").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Добавить") {
                        let shoe = RunningShoe(id: UUID(), name: clean, initialKm: km)
                        do {
                            if let photo { try ShoePictures.save(photo, id: shoe.id) }
                            add(shoe)
                            dismiss()
                        } catch { message = "Не удалось сохранить фото. Попробуй ещё раз или убери снимок." }
                    }.disabled(loading || clean.isEmpty || clean.count > 100 || duplicate || !(0...100000).contains(km))
                }
            }
            .sheet(isPresented: $search) {
                ShoeSearch(initial: clean) { model in
                    name = model.name
                    picker = nil
                    if remote != model.image || model.image == nil {
                        photo = nil
                        remote = model.image
                        loading = remote != nil
                    }
                    search = false
                }
            }
            .task(id: remote) {
                guard let remote else { return }
                await load { try await ShoeCatalog.download(remote) }
            }
            .task(id: picker) {
                guard let picker else { return }
                remote = nil
                await load {
                    guard let bytes = try await picker.loadTransferable(type: Data.self) else { throw URLError(.cannotDecodeContentData) }
                    return try await ShoeCatalog.thumbnail(bytes)
                }
            }
        }
    }

    @MainActor private func load(_ read: () async throws -> Data) async {
        loading = true
        photo = nil
        message = nil
        do {
            let value = try await read()
            guard !Task.isCancelled else { return }
            photo = value
        } catch {
            guard !Task.isCancelled else { return }
            message = "Фото не загрузилось. Можно выбрать своё или добавить пару без фото."
        }
        loading = false
    }
}

private struct ShoeSearch: View {
    @Environment(\.dismiss) private var dismiss
    @State private var query: String
    @State private var request: UUID?
    @State private var matches: [ShoeMatch] = []
    @State private var busy = false
    @State private var notice: String?
    let choose: (ShoeMatch) -> Void

    init(initial: String, choose: @escaping (ShoeMatch) -> Void) {
        _query = State(initialValue: initial)
        self.choose = choose
    }
    private static let brands = [
        "Nike", "adidas", "ASICS", "HOKA", "New Balance", "Brooks", "Saucony", "PUMA",
        "Mizuno", "On", "Salomon", "Altra", "Topo Athletic", "The North Face", "Merrell"
    ]
    private static let suggestions = [
        "adidas Adizero Boston 12", "adidas Adizero Adios Pro 4", "adidas Ultraboost 5",
        "ASICS Gel-Kayano 31", "ASICS Gel-Nimbus 27", "ASICS Novablast 5", "ASICS Superblast 2",
        "Brooks Ghost 16", "Brooks Glycerin 22", "HOKA Clifton 10", "HOKA Bondi 9", "HOKA Speedgoat 6",
        "Mizuno Wave Rider 28", "New Balance 1080 v14", "New Balance Rebel v4",
        "Nike Pegasus 41", "Nike Vomero 18", "Nike Alphafly 3", "Nike Vaporfly 3", "Nike Invincible 3",
        "On Cloudmonster 2", "PUMA Velocity Nitro 3", "PUMA Deviate Nitro 3", "Salomon Speedcross 6",
        "Saucony Endorphin Speed 4", "Saucony Ride 18", "Saucony Triumph 22"
    ]
    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var local: [String] {
        let terms = term.split(separator: " ")
        return Self.suggestions.filter { name in terms.allSatisfy { name.localizedCaseInsensitiveContains(String($0)) } }
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Например, ASICS Novablast", text: $query)
                        .autocorrectionDisabled().submitLabel(.search).onSubmit { submit() }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(Self.brands, id: \.self) { brand in
                                Button(brand) { query = brand + " " }
                                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
                            }
                        }
                    }
                    Button("Искать онлайн") { submit() }.disabled(term.count < 2 || busy)
                    if busy { ProgressView() }
                    if let notice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
                } footer: {
                    Text("Поиск по бренду или модели латиницей. При онлайн-поиске запрос отправляется в BlackToe Running и Running Lab.")
                }
                if !matches.isEmpty {
                    Section("Модели из каталогов") {
                        ForEach(matches) { item in
                            Button { choose(item) } label: {
                                HStack {
                                    AsyncImage(url: item.image) { phase in
                                        if let image = phase.image { image.resizable().scaledToFit() }
                                        else { Image(systemName: "shoe.2").foregroundStyle(.gray) }
                                    }.frame(width: 82, height: 64).background(.white, in: RoundedRectangle(cornerRadius: 10))
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(item.name).font(.subheadline.weight(.medium))
                                        Text(item.shop).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }
                if !local.isEmpty {
                    Section("Доступно офлайн") {
                        ForEach(local, id: \.self) { name in
                            Button(name) { choose(ShoeMatch(name: name, shop: "", image: nil, id: name)) }
                        }
                    }
                }
            }
            .navigationTitle("Поиск кроссовок").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Назад") { dismiss() } } }
            .onChange(of: query) { _, _ in
                request = nil
                busy = false
                matches = []
                notice = nil
            }
            .task(id: request) {
                guard let request else { return }
                let result = await ShoeCatalog.search(term)
                guard !Task.isCancelled, self.request == request else { return }
                matches = result.matches
                busy = false
                if result.failures == 2 { notice = "Каталоги недоступны. Можно выбрать офлайн или ввести название вручную." }
                else if result.failures == 1 { notice = "Один из каталогов недоступен. Результаты могут быть неполными." }
                else if matches.count >= 10 { notice = "Показаны первые совпадения. Уточни модель или номер версии." }
                else if matches.isEmpty { notice = "Попробуй другое написание или введи модель вручную." }
            }
        }
    }
    private func submit() {
        guard term.count >= 2, !busy else { return }
        busy = true
        notice = nil
        matches = []
        request = UUID()
    }
}

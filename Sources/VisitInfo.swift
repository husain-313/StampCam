//  VisitInfo.swift
//  Visit Details for each PDF: the result and time of the visit, who you met (name, personal
//  ID, phone) and the place's working hours. Stored privately in
//  the app, never inside the PDF, so you can copy or share it as text and paste it anywhere.

import SwiftUI
import UIKit

// MARK: - The details

struct VisitInfo: Codable, Equatable {
    var result: String = ""
    /// When the visit was. Starts as the time of the PDF's first photo.
    var visitTime: Date?
    var name: String = ""
    var personalID: String = ""
    var phone: String = ""
    /// The nationality of the person you met (since 4.8).
    var nationality: String = ""
    /// The place's commercial registration (CR): its name and number, like 12345-1.
    var crName: String = ""
    var crNumber: String = ""
    var workingHours: String = ""
    /// How many people work at the place (since 4.9), as you write it, like "11 عامل و12 عاملة".
    var workers: String = ""

    init() {}

    /// Details saved by 4.5-beta1/2 have no result, time or working hours yet.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        result = try c.decodeIfPresent(String.self, forKey: .result) ?? ""
        visitTime = try c.decodeIfPresent(Date.self, forKey: .visitTime)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        personalID = try c.decodeIfPresent(String.self, forKey: .personalID) ?? ""
        phone = try c.decodeIfPresent(String.self, forKey: .phone) ?? ""
        nationality = try c.decodeIfPresent(String.self, forKey: .nationality) ?? ""
        crName = try c.decodeIfPresent(String.self, forKey: .crName) ?? ""
        crNumber = try c.decodeIfPresent(String.self, forKey: .crNumber) ?? ""
        workers = try c.decodeIfPresent(String.self, forKey: .workers) ?? ""
        workingHours = VisitRecents.arabicHours(try c.decodeIfPresent(String.self, forKey: .workingHours) ?? "")
    }

    /// The things you typed. The visit time alone doesn't count: it's filled in for you.
    private var typed: [String] { [result, name, personalID, phone, nationality, crName, crNumber, workingHours, workers] }

    var isEmpty: Bool {
        typed.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    static let timeFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "hh:mm a"
        return f
    }()

    var timeText: String { visitTime.map { VisitInfo.timeFormat.string(from: $0) } ?? "" }

    /// The visit time for the Arabic text: "11:02 م" (ص in the morning). Digits stay 0–9.
    var arabicTimeText: String {
        timeText.replacingOccurrences(of: "AM", with: "ص").replacingOccurrences(of: "PM", with: "م")
    }

    /// The CR name is the PDF's name (see `placeName(for:)`). A PDF still named after its time
    /// falls back to a CR name typed before 4.7, when it had its own box.
    func crNameText(place: String) -> String {
        place.isEmpty ? crName.trimmingCharacters(in: .whitespacesAndNewlines) : place
    }

    /// One detail per line, each with its Arabic title ("رقم السجل: 123401").
    /// Arabic since 4.8, because the people the details are sent to read Arabic. The order is for
    /// reading, not the form's: the visit (time, result), then the place, then the person met.
    /// `place` is the PDF's name (see `placeName(for:)`).
    func text(place: String) -> String {
        [("وقت الزيارة", arabicTimeText), ("نتيجة الزيارة", result),
         ("اسم السجل", crNameText(place: place)), ("رقم السجل", crNumber), ("ساعات العمل", workingHours), ("عدد العمال", workers),
         ("الاسم", name), ("الجنسية", nationality), ("الرقم الشخصي", personalID), ("الهاتف", phone)]
            .map { ($0.0, $0.1.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.1.isEmpty }
            .map { "\($0.0): \($0.1)" }
            .joined(separator: "\n")
    }

    /// The CR name is the PDF's name, so renaming the PDF changes it too.
    /// A PDF still named after its time (like "5:17 PM" or "5:17 PM 2") has no name yet.
    static func placeName(for pdf: URL) -> String {
        let name = pdf.deletingPathExtension().lastPathComponent
        let isTime = name.range(of: #"^\d{1,2}[: ]\d{2}\s?(AM|PM|am|pm)( \d+)?$"#, options: .regularExpression) != nil
        return isTime ? "" : name
    }

    /// Arabic digits (٠–٩) become 0–9, so websites accept the numbers. Other text stays.
    static func westernDigits(_ text: String) -> String {
        let arabic = Array("٠١٢٣٤٥٦٧٨٩"), persian = Array("۰۱۲۳۴۵۶۷۸۹")
        return String(text.map { ch in
            if let i = arabic.firstIndex(of: ch) ?? persian.firstIndex(of: ch) { return Character("\(i)") }
            return ch
        })
    }

    /// 0–9 with - or /, for the CR number (like 12345-1).
    static func crDigits(_ text: String) -> String {
        westernDigits(text).filter { $0.isASCII && ($0.isNumber || $0 == "-" || $0 == "/") }
    }

    /// Only 0–9 (and + or spaces), for the personal ID and phone.
    static func digits(_ text: String) -> String {
        westernDigits(text).filter { $0.isASCII && ($0.isNumber || $0 == "+" || $0 == " ") }
    }
}

// MARK: - Recent answers

/// Ready-made choices, then the last visit results and working hours you typed, as one-tap buttons.
enum VisitRecents {
    static let results = ["قائمة", "مغلقة", "غير قائمة", "مخالفة"]
    static let workingHours = ["24/7", "9 صباحاً - 5 مساءً"]

    /// Before 4.8 this choice was in English. It turns into the Arabic one.
    static func arabicHours(_ hours: String) -> String {
        hours.trimmingCharacters(in: .whitespacesAndNewlines) == "9 am to 5 pm" ? "9 صباحاً - 5 مساءً" : hours
    }

    /// The ready-made choices first, then your own recent ones (no repeats).
    static func choices(_ key: String, fixed: [String]) -> [String] {
        fixed + list(key).filter { !fixed.contains($0) }
    }

    static func list(_ key: String) -> [String] {
        var seen = Set<String>()
        return (UserDefaults.standard.stringArray(forKey: key) ?? [])
            .map { key == Keys.recentWorkingHours ? arabicHours($0) : $0 }
            .filter { seen.insert($0).inserted }
    }

    static func remember(_ value: String, key: String) {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        let list = [value] + list(key).filter { $0 != value }
        UserDefaults.standard.set(Array(list.prefix(6)), forKey: key)
    }
}

// MARK: - Saved for each PDF

enum VisitStore {
    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("VisitInfo", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func file(for pdf: URL) -> URL {
        folder.appendingPathComponent(pdf.lastPathComponent + ".json")
    }

    static func load(for pdf: URL) -> VisitInfo? {
        guard let data = try? Data(contentsOf: file(for: pdf)),
              let info = try? JSONDecoder().decode(VisitInfo.self, from: data),
              !info.isEmpty else { return nil }
        return info
    }

    static func save(_ info: VisitInfo, for pdf: URL) {
        guard !info.isEmpty, let data = try? JSONEncoder().encode(info) else {
            delete(for: pdf)
            return
        }
        try? data.write(to: file(for: pdf), options: .atomic)
    }

    static func delete(for pdf: URL) {
        try? FileManager.default.removeItem(at: file(for: pdf))
    }

    /// The PDF was renamed.
    static func move(from old: URL, to new: URL) {
        guard old != new else { return }
        try? FileManager.default.removeItem(at: file(for: new))
        try? FileManager.default.moveItem(at: file(for: old), to: file(for: new))
    }

    /// Forgets the details of PDFs that are gone (deleted or renamed in the Files app).
    static func removeOrphans(keeping pdfs: [URL]) {
        let keep = Set(pdfs.map { $0.lastPathComponent + ".json" })
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where !keep.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}

// MARK: - Visit Details sheet

struct VisitInfoSheet: View {
    let url: URL
    /// When the first photo was taken: the starting visit time.
    let takenAt: Date
    var onClose: () -> Void
    @State private var info = VisitInfo()
    @State private var copied: String?
    @State private var sharing = false
    @FocusState private var focus: Field?
    /// The CR name: the PDF's name.
    private var place: String { info.crNameText(place: VisitInfo.placeName(for: url)) }

    enum Field: CaseIterable { case result, cr, hours, workers, name, nationality, id, phone }

    var body: some View {
        NavigationStack {
            Form {
                // One list, in the same order as the copied details (since 4.9): the visit, the place,
                // then the person you met. The words are only shown while a box is empty.
                Section {
                    HStack {
                        DatePicker("Visit Time",
                                   selection: Binding(get: { info.visitTime ?? takenAt },
                                                      set: { info.visitTime = $0 }),
                                   displayedComponents: .hourAndMinute)
                            .foregroundStyle(.secondary)
                            .environment(\.locale, Locale(identifier: "en_US_POSIX"))
                        copyButton(info.timeText, label: "Visit Time")
                    }
                    field("Visit Result", text: $info.result, field: .result)
                    recents(Keys.recentVisitResults, fixed: VisitRecents.results, current: info.result) { info.result = $0 }
                    // Always the PDF's name: rename the PDF to change it.
                    HStack {
                        Text(place.isEmpty ? "CR Name (rename the PDF)" : place)
                            .foregroundStyle(place.isEmpty ? .secondary : .primary)
                            .lineLimit(2)
                        Spacer()
                        copyButton(place, label: "CR Name")
                    }
                    field("CR Number", text: $info.crNumber, field: .cr)
                    field("Working Hours", text: $info.workingHours, field: .hours)
                    recents(Keys.recentWorkingHours, fixed: VisitRecents.workingHours, current: info.workingHours) { info.workingHours = $0 }
                    field("Number of Workers", text: $info.workers, field: .workers)
                    field("Name", text: $info.name, field: .name)
                    field("Nationality", text: $info.nationality, field: .nationality)
                    recents(Keys.recentNationalities, fixed: [], current: info.nationality) { info.nationality = $0 }
                    field("Personal ID", text: $info.personalID, field: .id)
                    field("Phone", text: $info.phone, field: .phone)
                }
                .glassRow()

                Section {
                    Button { copy(info.text(place: place), label: "All details") } label: {
                        Label("Copy All Details", systemImage: "doc.on.doc")
                    }
                    Button {
                        // WhatsApp drops text sent with a file, so the details are copied instead:
                        // paste them in the chat after the PDF.
                        copy(info.text(place: place), label: "Details")
                        sharing = true
                    } label: {
                        Label("Share PDF and Copy Details", systemImage: "square.and.arrow.up")
                    }
                    ShareLink(item: info.text(place: place)) {
                        Label("Share Details Only", systemImage: "text.bubble")
                    }
                }
                .disabled(info.isEmpty)
                .glassRow()

                if !info.isEmpty {
                    Section {
                        Button("Clear Details", role: .destructive) {
                            info = VisitInfo()
                            info.visitTime = takenAt
                            Haptics.tap()
                        }
                    }
                    .glassRow()
                }
            }
            .navigationTitle("Visit Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { saveAndClose() }.bold()
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(focus == .phone ? "Done" : "Next") { next() }
                }
            }
            .overlay(alignment: .bottom) {
                if let copied {
                    Text("\(copied) copied")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .glass(Capsule())
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .sheet(isPresented: $sharing) {
                ActivitySheet(items: [url])
                    .presentationDetents([.medium, .large])
            }
            .onChange(of: info) { _, new in VisitStore.save(new, for: url) }
            .onAppear {
                info = VisitStore.load(for: url) ?? VisitInfo()
                if info.visitTime == nil { info.visitTime = takenAt }
                if info.isEmpty { focus = .result }
            }
            .onDisappear(perform: rememberRecents)
        }
        .glassSheet()
    }

    // MARK: Rows

    private func field(_ title: String, text: Binding<String>, field: Field) -> some View {
        let keyboard: UIKeyboardType = field == .id ? .numberPad : (field == .phone ? .phonePad : (field == .cr ? .numbersAndPunctuation : .default))
        let contentType: UITextContentType? = field == .name ? .name : (field == .phone ? .telephoneNumber : nil)
        let numbersOnly = field == .id || field == .phone
        return HStack {
            TextField(title, text: text, axis: field == .result ? .vertical : .horizontal)
                .lineLimit(field == .result ? 1...4 : 1...1)
                .keyboardType(keyboard)
                .textContentType(contentType)
                .autocorrectionDisabled(field != .result)
                .focused($focus, equals: field)
                .submitLabel(field == .phone ? .done : .next)
                .onSubmit(next)
                .onChange(of: text.wrappedValue) { _, value in
                    // Numbers are always 0–9, so websites accept them.
                    let clean = numbersOnly ? VisitInfo.digits(value)
                    : field == .cr ? VisitInfo.crDigits(value) : VisitInfo.westernDigits(value)
                    if clean != value { text.wrappedValue = clean }
                }
            copyButton(text.wrappedValue, label: title)
        }
    }

    @ViewBuilder
    private func copyButton(_ value: String, label: String) -> some View {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty {
            Button { copy(value, label: label) } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Copy \(label)")
        }
    }

    /// Choices as small buttons: tap one to fill the box. The one in the box is yellow.
    @ViewBuilder
    private func recents(_ key: String, fixed: [String], current: String, pick: @escaping (String) -> Void) -> some View {
        let choices = VisitRecents.choices(key, fixed: fixed)
        let chosen = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !choices.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(choices, id: \.self) { choice in
                        Button {
                            pick(choice)
                            Haptics.tick()
                        } label: {
                            Text(choice)
                                .font(.footnote.weight(choice == chosen ? .bold : .regular))
                                .lineLimit(1)
                                .foregroundStyle(choice == chosen ? Color.black : Color.accentColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(choice == chosen ? Color.yellow : Color.white.opacity(0.12)))
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }

    // MARK: Actions

    private func next() {
        let all = Field.allCases
        if let focus, let i = all.firstIndex(of: focus), i + 1 < all.count {
            self.focus = all[i + 1]
        } else {
            focus = nil
        }
    }

    private func copy(_ text: String, label: String) {
        guard !text.isEmpty else { return }
        UIPasteboard.general.string = text
        Haptics.tap()
        withAnimation { copied = label }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation { if copied == label { copied = nil } }
        }
    }

    private func rememberRecents() {
        VisitRecents.remember(info.result, key: Keys.recentVisitResults)
        VisitRecents.remember(info.workingHours, key: Keys.recentWorkingHours)
        VisitRecents.remember(info.nationality, key: Keys.recentNationalities)
    }

    private func saveAndClose() {
        VisitStore.save(info, for: url)
        rememberRecents()
        onClose()
    }
}

// MARK: - Sharing a PDF that has Visit Details

/// PDFs being shared from Your PDFs (one, or several from Select).
struct SharedPDF: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// A short message at the top of Your PDFs (like "Details copied").
struct TopToast: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "doc.on.clipboard")
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glass(Capsule())
            .padding(.top, 8)
            .padding(.horizontal, 16)
            .transition(.move(edge: .top).combined(with: .opacity))
    }
}

// MARK: - System share sheet

/// The system share sheet, which can tell us when sharing finished (ShareLink can't).
struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    /// Called with true when something was shared, false when cancelled.
    var onFinish: (Bool) -> Void = { _ in }

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, _ in onFinish(completed) }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

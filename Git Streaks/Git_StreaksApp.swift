// GitStreakApp.swift
// Minimal macOS menu bar app showing a GitHub-style contributions heatmap
// Requirements: macOS 13+, SwiftUI, MenuBarExtra, async/await, single-file

import SwiftUI
import AppKit
import Security
import Combine

// MARK: - App Entry

@main
struct GitStreakApp: App {
    var body: some Scene {
        MenuBarExtra("GitStreak", systemImage: "chart.bar.doc.horizontal.fill") {
            GitStreakContentView()
                .frame(minWidth: 800, minHeight: 200)
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - View Model

@MainActor
final class GitStreakModel: ObservableObject {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case error(String)
        case usingDummyData(reason: String)
    }

    @Published var weeks: [Week] = []
    @Published var state: LoadState = .idle
    @Published var username:String="haard18"
//        if !env.isEmpty { return env }
//        let envFile = DotEnv.load()
//        return (envFile.username ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    private var token: String? {
        return env.GITHUB_TOKEN
    }

    init() {
        // Load dummy data first for immediate display
        weeks = DummyData.makeWeeks()
        state = .usingDummyData(reason: "Loading...")
        // Then load real data
        Task { await reload() }
    }

    func reload() async {
        state = .loading
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let token = token?.trimmingCharacters(in: .whitespacesAndNewlines), token.isEmpty == false, user.isEmpty == false else {
            // Use dummy data if we don't have creds
            withAnimation { weeks = DummyData.makeWeeks() }
            state = .usingDummyData(reason: missingReason(for: user))
            return
        }

        do {
            let fetched = try await GitHubAPI.fetchContributions(login: user, token: token)
            withAnimation { weeks = fetched }
            state = .loaded
        } catch {
            // Fallback to dummy data on error
            withAnimation { weeks = DummyData.makeWeeks() }
            state = .error(error.localizedDescription)
        }
    }

    private func missingReason(for user: String) -> String {
        if (token ?? "").isEmpty && user.isEmpty { return "Missing GITHUB_TOKEN and GITHUB_USERNAME" }
        if (token ?? "").isEmpty { return "Missing GITHUB_TOKEN" }
        if user.isEmpty { return "Missing GITHUB_USERNAME" }
        return "Missing credentials"
    }
}

// MARK: - Stats
extension GitStreakModel {
    var totalContributions: Int {
        weeks.flatMap { $0.contributionDays }.reduce(0) { $0 + $1.contributionCount }
    }

    var currentStreak: Int {
        // Flatten days in chronological order
        let days = weeks.flatMap { $0.contributionDays }
        let sorted = days.sorted { $0.date < $1.date }
        var streak = 0
        for day in sorted.reversed() {
            if day.contributionCount > 0 {
                streak += 1
            } else {
                break
            }
        }
        return streak
    }
    
    var longestStreak: Int {
        let days = weeks.flatMap { $0.contributionDays }.sorted { $0.date < $1.date }
        var maxStreak = 0
        var currentStreak = 0
        
        for day in days {
            if day.contributionCount > 0 {
                currentStreak += 1
                maxStreak = max(maxStreak, currentStreak)
            } else {
                currentStreak = 0
            }
        }
        return maxStreak
    }
}

// MARK: - Views

fileprivate struct GitStreakContentView: View {
    @StateObject private var model = GitStreakModel()

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                Image(systemName: "flame.fill")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.orange)
                    .font(.title2)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text("GitStreak")
                        .font(.headline)
                        .fontWeight(.semibold)
                    
                    if case .loaded = model.state, !model.username.isEmpty {
                        Text("@\(model.username)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if case .usingDummyData(let reason) = model.state {
                        Text(reason)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    } else if case .error = model.state {
                        Text("Failed to load data")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                
                Spacer()
                
                // Stats
                if !model.weeks.isEmpty {
                    HStack(spacing: 16) {
                        StatBadge(label: "Total", value: "\(model.totalContributions)")
                        StatBadge(label: "Current", value: "\(model.currentStreak)")
                        StatBadge(label: "Longest", value: "\(model.longestStreak)")
                    }
                }
                
                Button {
                    Task { await model.reload() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14))
                }
                .buttonStyle(.borderless)
                .help("Refresh contributions")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(nsColor: .controlBackgroundColor))
            
            Divider()
            
            // Contribution graph
            HStack(spacing: 8) {
                // Day labels
                VStack(alignment: .trailing, spacing: 3) {
                    Spacer().frame(height: 10)
                    Text("Mon").font(.system(size: 8)).foregroundStyle(.secondary)
                    Spacer().frame(height: 10)
                    Text("Wed").font(.system(size: 8)).foregroundStyle(.secondary)
                    Spacer().frame(height: 10)
                    Text("Fri").font(.system(size: 8)).foregroundStyle(.secondary)
                    Spacer().frame(height: 10)
                }
                .frame(width: 24)
                
                GraphGrid(weeks: model.weeks)
                    .opacity(model.state == .loading ? 0.5 : 1.0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            
            Divider()
            
            // Footer with controls
            HStack(spacing: 8) {
                TextField("GitHub username", text: $model.username)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                
                Button("Load Data") {
                    Task { await model.reload() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                
                Spacer()
                
                if model.state == .loading {
                    ProgressView()
                        .scaleEffect(0.7)
                        .frame(width: 16, height: 16)
                }
                
                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(nsColor: .controlBackgroundColor))
        }
        .frame(minWidth: 800, idealWidth: 850, minHeight: 200, idealHeight: 220)
    }
}

struct StatBadge: View {
    let label: String
    let value: String
    
    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 50)
    }
}

struct GraphGrid: View {
    let weeks: [Week]

    private let squareSize: CGFloat = 11
    private let spacing: CGFloat = 3

    var body: some View {
        HStack(alignment: .top, spacing: spacing) {
            ForEach(weeks.indices, id: \.self) { wIdx in
                VStack(spacing: spacing) {
                    let days = padded(weeks[wIdx].contributionDays)
                    ForEach(days.indices, id: \.self) { dIdx in
                        let day = days[dIdx]
                        ContributionCell(day: day, size: squareSize)
                    }
                }
            }
        }
    }

    private func padded(_ days: [ContributionDay]) -> [ContributionDay] {
        // Ensure 7 rows (Sun-Sat), pad with blanks if needed
        if days.count >= 7 { return Array(days.prefix(7)) }
        let deficit = 7 - days.count
        let blanks: [ContributionDay] = (0..<deficit).map { _ in
            ContributionDay(color: "#ebedf0", date: "", contributionCount: 0)
        }
        return days + blanks
    }
}

// Individual cell with hover scale animation
private struct ContributionCell: View {
    let day: ContributionDay
    let size: CGFloat
    @State private var hovering = false

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(Color(hex: day.color) ?? Color.gray.opacity(0.2))
            .frame(width: size, height: size)
            .overlay(
                RoundedRectangle(cornerRadius: 2)
                    .stroke(Color.black.opacity(0.05), lineWidth: 0.5)
            )
            .scaleEffect(hovering ? 1.15 : 1.0)
            .animation(.easeInOut(duration: 0.15), value: hovering)
            .onHover { hovering = $0 }
            .help(day.date.isEmpty ? "No data" : "\(day.date)\n\(day.contributionCount) contributions")
            .accessibilityLabel(Text("\(day.date), \(day.contributionCount) contributions"))
    }
}

// MARK: - API

enum GitHubAPI {
    struct GraphQLResponse: Decodable {
        let data: DataContainer?
        let errors: [GraphQLError]?
    }

    struct GraphQLError: Decodable { let message: String }

    struct DataContainer: Decodable { let user: User? }
    struct User: Decodable { let contributionsCollection: ContributionsCollection }
    struct ContributionsCollection: Decodable { let contributionCalendar: ContributionCalendar }
    struct ContributionCalendar: Decodable { let weeks: [Week] }
}

struct Week: Decodable, Identifiable {
    let contributionDays: [ContributionDay]
    var id: String { contributionDays.first?.date ?? UUID().uuidString }
}

struct ContributionDay: Decodable, Identifiable {
    let color: String
    let date: String
    let contributionCount: Int
    var id: String { date + "-" + String(contributionCount) }
}

extension GitHubAPI {
    static func fetchContributions(login: String, token: String) async throws -> [Week] {
        let endpoint = URL(string: "https://api.github.com/graphql")!
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.addValue("application/json", forHTTPHeaderField: "Accept")
        request.addValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.addValue("GitStreak/1.0 (macOS)", forHTTPHeaderField: "User-Agent")

        let query = """
        query($login: String!) {
          user(login: $login) {
            contributionsCollection {
              contributionCalendar {
                weeks {
                  contributionDays {
                    color
                    date
                    contributionCount
                  }
                }
              }
            }
          }
        }
        """

        let body: [String: Any] = [
            "query": query,
            "variables": ["login": login]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "GitStreak", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        guard (200..<300).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw NSError(domain: "GitStreak", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }

        let decoded = try JSONDecoder().decode(GraphQLResponse.self, from: data)
        if let e = decoded.errors, !e.isEmpty {
            throw NSError(domain: "GitStreak", code: -2, userInfo: [NSLocalizedDescriptionKey: e.map{ $0.message }.joined(separator: ", ")])
        }
        guard let weeks = decoded.data?.user?.contributionsCollection.contributionCalendar.weeks else {
            throw NSError(domain: "GitStreak", code: -3, userInfo: [NSLocalizedDescriptionKey: "No data"])
        }
        return weeks
    }
}

// MARK: - Utilities

extension Color {
    init?(hex: String) {
        var hexString = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if hexString.hasPrefix("#") { hexString.removeFirst() }

        var rgbValue: UInt64 = 0
        guard Scanner(string: hexString).scanHexInt64(&rgbValue) else { return nil }

        let r, g, b, a: Double
        switch hexString.count {
        case 6: // RRGGBB
            r = Double((rgbValue & 0xFF0000) >> 16) / 255.0
            g = Double((rgbValue & 0x00FF00) >> 8) / 255.0
            b = Double(rgbValue & 0x0000FF) / 255.0
            a = 1.0
        case 8: // RRGGBBAA
            r = Double((rgbValue & 0xFF000000) >> 24) / 255.0
            g = Double((rgbValue & 0x00FF0000) >> 16) / 255.0
            b = Double((rgbValue & 0x0000FF00) >> 8) / 255.0
            a = Double(rgbValue & 0x000000FF) / 255.0
        default:
            return nil
        }

        self = Color(NSColor(srgbRed: r, green: g, blue: b, alpha: a))
    }
}

enum DummyData {
    // GitHub-like palette (light mode)
    static let palette = ["#ebedf0", "#9be9a8", "#40c463", "#30a14e", "#216e39"]

    static func makeWeeks(weeksCount: Int = 52) -> [Week] {
        var result: [Week] = []
        let calendar = Calendar.current
        let today = Date()

        for w in 0..<weeksCount {
            var days: [ContributionDay] = []
            for d in 0..<7 {
                let offset = ((weeksCount - 1 - w) * 7) + (6 - d)
                let date = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
                let dateString = ISO8601DateFormatter().string(from: date).prefix(10).description
                let count = Int.random(in: 0...15)
                let color = palette[colorIndex(for: count)]
                days.append(ContributionDay(color: color, date: dateString, contributionCount: count))
            }
            result.append(Week(contributionDays: days))
        }
        return result
    }

    private static func colorIndex(for count: Int) -> Int {
        switch count {
        case 0: return 0
        case 1...3: return 1
        case 4...7: return 2
        case 8...11: return 3
        default: return 4
        }
    }
}

// MARK: - Keychain helpers
private let gitstreakService = "GitStreakToken"
private let gitstreakAccount = "GitHub"

@discardableResult
func saveTokenToKeychain(_ token: String) -> Bool {
    let data = Data(token.utf8)

    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: gitstreakService,
        kSecAttrAccount as String: gitstreakAccount
    ]
    SecItemDelete(query as CFDictionary)

    let attributes: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: gitstreakService,
        kSecAttrAccount as String: gitstreakAccount,
        kSecValueData as String: data,
        kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
    ]
    let status = SecItemAdd(attributes as CFDictionary, nil)
    return status == errSecSuccess
}

func loadTokenFromKeychain() -> String? {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: gitstreakService,
        kSecAttrAccount as String: gitstreakAccount,
        kSecReturnData as String: true,
        kSecMatchLimit as String: kSecMatchLimitOne
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess, let data = item as? Data else { return nil }
    return String(data: data, encoding: .utf8)
}

// MARK: - .env loader
struct DotEnv {
    let username: String?
    let token: String?

    static func load() -> DotEnv {
        let fm = FileManager.default
        let base = (fm.homeDirectoryForCurrentUser as NSURL).appendingPathComponent("Library/Application Support/GitStreak/.env")!
        guard let data = try? Data(contentsOf: base), let raw = String(data: data, encoding: .utf8) else {
            return DotEnv(username: nil, token: nil)
        }
        var u: String?
        var t: String?
        raw.split(whereSeparator: { "\n\r".contains($0) }).forEach { lineSub in
            let line = String(lineSub)
            if line.hasPrefix("GITHUB_USERNAME=") {
                u = String(line.dropFirst("GITHUB_USERNAME=".count))
            } else if line.hasPrefix("GITHUB_TOKEN=") {
                t = String(line.dropFirst("GITHUB_TOKEN=".count))
            }
        }
        return DotEnv(username: u, token: t)
    }
}

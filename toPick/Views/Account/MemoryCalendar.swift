import SwiftUI

/// 毎日撮った写真を並べた思い出カレンダー
struct MemoryCalendar: View {
    let uid: String
    @State private var month: Date = MemoryCalendar.startOfMonth(for: DayClock.topicDate())
    @State private var cache: [String: [String: [Post]]] = [:]
    @State private var loading = false
    @State private var dragX: CGFloat = 0
    /// 次の月へ進んだか (切り替えアニメーションの向き)
    @State private var forward = true

    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        c.firstWeekday = 1
        return c
    }

    private static func startOfMonth(for topicDate: String) -> Date {
        let parts = topicDate.split(separator: "-").compactMap { Int($0) }
        let comps = DateComponents(year: parts.first, month: parts.count > 1 ? parts[1] : 1, day: 1)
        return calendar.date(from: comps) ?? .now
    }

    private var key: String {
        let c = Self.calendar.dateComponents([.year, .month], from: month)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    private var days: [Int?] {
        let cal = Self.calendar
        let count = cal.range(of: .day, in: .month, for: month)?.count ?? 30
        let lead = cal.component(.weekday, from: month) - 1
        return Array(repeating: nil, count: lead) + (1...count).map { Optional($0) }
    }

    private var isCurrentMonth: Bool { key == String(DayClock.topicDate().prefix(7)) }

    var body: some View {
        let posts = cache[key] ?? [:]
        VStack(spacing: 12) {
            HStack {
                Button {
                    shift(-1)
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 36, height: 36)
                }
                Spacer()
                VStack(spacing: 2) {
                    Text(month.formatted(.dateTime.year().month(.wide).locale(Locale(identifier: "ja_JP"))))
                        .font(.headline)
                    Text("\(posts.count) 日 撮影")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    shift(1)
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 36, height: 36)
                }
                .disabled(isCurrentMonth)
            }
            .buttonStyle(.plain)
            .font(.headline)
            .padding(.horizontal, 10)

            let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(["日", "月", "火", "水", "木", "金", "土"], id: \.self) { w in
                    Text(w)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                    if let day {
                        cell(day: day, posts: posts[dateString(day)] ?? [])
                    } else {
                        Color.clear.aspectRatio(3.0 / 4.0, contentMode: .fit)
                    }
                }
            }
            .id(key)
            .transition(.push(from: forward ? .trailing : .leading))
            .offset(x: dragX)
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
            .simultaneousGesture(swipe)
            .overlay {
                if loading { ProgressView() }
            }
        }
        .task(id: key) { await load() }
    }

    private func dateString(_ day: Int) -> String { "\(key)-" + String(format: "%02d", day) }

    @ViewBuilder
    private func cell(day: Int, posts: [Post]) -> some View {
        let isToday = dateString(day) == DayClock.topicDate()
        let base = RoundedRectangle(cornerRadius: 8, style: .continuous)
        if let post = posts.first {
            // その日の投稿だけを上下で送れるように開く
            NavigationLink(value: PostListRoute(posts: posts, startId: post.stableId, title: "\(month.formatted(.dateTime.month(.defaultDigits).locale(Locale(identifier: "ja_JP"))))\(day)日")) {
                Color.clear
                    .aspectRatio(3.0 / 4.0, contentMode: .fit)
                    .overlay {
                        if let img = ImageCache.shared.image(for: "post-\(post.id ?? "")", data: post.displayData) {
                            Image(uiImage: img).resizable().scaledToFill()
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if posts.count > 1 {
                            Text("\(posts.count)")
                                .font(.system(size: 9, weight: .heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .background(.black.opacity(0.5), in: Capsule())
                                .padding(3)
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        Text("\(day)")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 2)
                            .padding(4)
                    }
                    .clipShape(base)
            }
            .buttonStyle(.plain)
        } else {
            base
                .fill(Color.primary.opacity(0.05))
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .overlay {
                    Text("\(day)")
                        .font(.caption2.weight(isToday ? .heavy : .regular))
                        .foregroundStyle(isToday ? Color.brand : .secondary)
                }
                .overlay {
                    if isToday { base.strokeBorder(Color.brand, lineWidth: 1.5) }
                }
        }
    }

    private func shift(_ delta: Int) {
        guard delta < 0 || !isCurrentMonth,
              let d = Self.calendar.date(byAdding: .month, value: delta, to: month) else { return }
        Haptics.tap()
        forward = delta > 0
        withAnimation(.smooth(duration: 0.35)) {
            dragX = 0
            month = d
        }
    }

    /// 左へスワイプで次の月、右へスワイプで前の月
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 16)
            .onChanged { v in
                let dx = v.translation.width
                guard abs(dx) > abs(v.translation.height) * 1.3 else { return }
                // 今月より先へは進めないので、引っぱりを弱める
                dragX = (dx < 0 && isCurrentMonth) ? dx * 0.25 : dx * 0.6
            }
            .onEnded { v in
                let dx = v.translation.width
                let predicted = v.predictedEndTranslation.width
                if (dx < -60 || predicted < -200) && !isCurrentMonth {
                    shift(1)
                } else if dx > 60 || predicted > 200 {
                    shift(-1)
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { dragX = 0 }
                }
            }
    }

    private func load() async {
        let k = key
        guard cache[k] == nil else { return }
        loading = true
        defer { loading = false }
        // 1日の区切りは 5:00 (JST)
        let start = month.addingTimeInterval(5 * 3600)
        guard let next = Self.calendar.date(byAdding: .month, value: 1, to: month) else { return }
        let end = next.addingTimeInterval(5 * 3600)
        guard let list = try? await PostService.posts(of: uid, from: start, to: end) else { return }
        var byDay: [String: [Post]] = [:]
        // 古い順に並べる (カレンダーにはその日の最初の1枚を出す)
        for p in list.sorted(by: { $0.createdAt < $1.createdAt }) where p.date.hasPrefix(k) {
            byDay[p.date, default: []].append(p)
        }
        cache[k] = byDay
    }
}

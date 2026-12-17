import SwiftUI

let up = Color(red: 0.13, green: 0.77, blue: 0.55)
let down = Color(red: 0.94, green: 0.38, blue: 0.43)
let card = Color(red: 0.10, green: 0.11, blue: 0.14)
let bg = Color(red: 0.06, green: 0.07, blue: 0.09)
let gold = Color(red: 0.96, green: 0.69, blue: 0.15)

func eur(_ v: Double) -> String { v.formatted(.currency(code: "EUR")) }
func signed(_ v: Double) -> String { (v >= 0 ? "+" : "") + eur(v) }

struct Poly: Shape {
    let pts: [CGPoint]
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + pts[0].x * r.width, y: r.minY + pts[0].y * r.height))
        for q in pts.dropFirst() { p.addLine(to: CGPoint(x: r.minX + q.x * r.width, y: r.minY + q.y * r.height)) }
        p.closeSubpath()
        return p
    }
}

/// Flat three-tone gold bar, the same mark as the app icon.
struct LogoMark: View {
    var body: some View {
        ZStack {
            Poly(pts: [CGPoint(x: 0, y: 0.3235), CGPoint(x: 0.7778, y: 0.3235), CGPoint(x: 0.6944, y: 1), CGPoint(x: 0.0833, y: 1)])
                .fill(Color(red: 0.96, green: 0.69, blue: 0.15))
            Poly(pts: [CGPoint(x: 0.7778, y: 0.3235), CGPoint(x: 1, y: 0), CGPoint(x: 0.9167, y: 0.6765), CGPoint(x: 0.6944, y: 1)])
                .fill(Color(red: 0.79, green: 0.54, blue: 0.07))
            Poly(pts: [CGPoint(x: 0, y: 0.3235), CGPoint(x: 0.7778, y: 0.3235), CGPoint(x: 1, y: 0), CGPoint(x: 0.2222, y: 0)])
                .fill(Color(red: 1, green: 0.84, blue: 0.43))
        }
    }
}

struct ContentView: View {
    var body: some View {
        TabView {
            PortfolioView().tabItem { Label("Portfolio", systemImage: "chart.pie.fill") }
            DetailChartView().tabItem { Label("Charts", systemImage: "chart.xyaxis.line") }
        }
        .tint(gold)
    }
}

struct PortfolioView: View {
    @EnvironmentObject var s: Store
    @State private var editing: Holding?
    @State private var adding = false

    var body: some View {
        ZStack {
            bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    chartBlock
                    periods
                    holdingsBlock
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
            }
            .refreshable { await s.refresh() }
        }
        .sheet(item: $editing) { HoldingForm(h: $0).environmentObject(s) }
        .sheet(isPresented: $adding) {
            HoldingForm(h: Holding(name: "", url: "", bars: 1, gramsPerBar: 5, paid: 0)).environmentObject(s)
        }
    }

    var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                HStack(spacing: 8) {
                    LogoMark().frame(width: 34, height: 21)
                    Text("Gold").font(.system(size: 18, weight: .bold))
                }
                Spacer()
                Button { adding = true } label: {
                    Image(systemName: "plus").foregroundColor(gold).frame(width: 34, height: 34).background(card).clipShape(Circle())
                }
            }.padding(.top, 8)
            Text("Total value").font(.footnote).foregroundColor(.gray).padding(.top, 10)
            Text(s.total > 0 ? eur(s.total) : "—").font(.system(size: 38, weight: .bold))
            if s.paid > 0 {
                Text("\(signed(s.result)) (\(s.resultPct >= 0 ? "+" : "")\(String(format: "%.2f", s.resultPct))%)")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(s.result >= 0 ? up : down)
            }
            if !s.status.isEmpty { Text(s.status).font(.footnote).foregroundColor(s.status == "Updating…" ? .gray : down) }
        }
    }

    var chartBlock: some View {
        Group {
            if s.chart.count > 1 { LineChart(pts: s.chart).frame(height: 150) }
            else { Text(s.holdings.isEmpty ? "Add a holding to see the chart" : (s.chartNote.isEmpty ? "Loading chart…" : s.chartNote))
                    .font(.footnote).foregroundColor(.gray).multilineTextAlignment(.center).padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 150) }
        }
    }

    var periods: some View {
        HStack {
            ForEach(Period.allCases, id: \.self) { p in
                Button { s.period = p } label: {
                    Text(p.rawValue).font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(s.period == p ? Color(red: 0.16, green: 0.18, blue: 0.22) : .clear)
                        .foregroundColor(s.period == p ? .white : .gray)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    var holdingsBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Holdings").font(.system(size: 15, weight: .semibold)).padding(.top, 10)
            if s.holdings.isEmpty {
                Text("No holdings yet.\nTap + and add your gold.")
                    .multilineTextAlignment(.center).font(.footnote).foregroundColor(.gray)
                    .frame(maxWidth: .infinity).padding(28).background(card).clipShape(RoundedRectangle(cornerRadius: 14))
            }
            ForEach(s.holdings) { h in
                Button { editing = h } label: { row(h) }.buttonStyle(.plain)
            }
        }
    }

    func row(_ h: Holding) -> some View {
        let v = h.value
        let r = v.map { $0 - h.paid }
        return HStack(spacing: 12) {
            Text("Au").font(.system(size: 14, weight: .bold)).foregroundColor(Color(red: 0.9, green: 0.75, blue: 0.3))
                .frame(width: 40, height: 40).background(Color(red: 0.2, green: 0.18, blue: 0.1)).clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(h.name).font(.system(size: 15, weight: .semibold))
                Text("\(h.bars) × \(h.gramsPerBar.formatted()) g · paid \(eur(h.paid))").font(.system(size: 12)).foregroundColor(.gray)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(v.map(eur) ?? "—").font(.system(size: 15, weight: .semibold))
                if let r = r {
                    Text("\(signed(r)) (\(String(format: "%.1f", h.paid > 0 ? r / h.paid * 100 : 0))%)")
                        .font(.system(size: 12)).foregroundColor(r >= 0 ? up : down)
                }
            }
        }
        .padding(14).background(card).clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct LineChart: View {
    let pts: [Pt]
    var body: some View {
        GeometryReader { g in
            let vs = pts.map { $0.v }
            let lo = vs.min() ?? 0, hi = vs.max() ?? 1
            let span = Swift.max(hi - lo, 0.0001)
            let t0 = pts.first!.t.timeIntervalSince1970
            let dt = Swift.max(pts.last!.t.timeIntervalSince1970 - t0, 1)
            let col = (pts.last!.v >= pts.first!.v) ? up : down
            let point: (Pt) -> CGPoint = { p in
                CGPoint(x: (p.t.timeIntervalSince1970 - t0) / dt * g.size.width,
                        y: g.size.height * 0.95 - (p.v - lo) / span * g.size.height * 0.9)
            }
            ZStack {
                Path { path in
                    path.move(to: point(pts[0]))
                    for p in pts.dropFirst() { path.addLine(to: point(p)) }
                    path.addLine(to: CGPoint(x: g.size.width, y: g.size.height))
                    path.addLine(to: CGPoint(x: 0, y: g.size.height))
                    path.closeSubpath()
                }.fill(LinearGradient(colors: [col.opacity(0.25), col.opacity(0)], startPoint: .top, endPoint: .bottom))
                Path { path in
                    path.move(to: point(pts[0]))
                    for p in pts.dropFirst() { path.addLine(to: point(p)) }
                }.stroke(col, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            }
        }
    }
}

struct HoldingForm: View {
    @EnvironmentObject var s: Store
    @Environment(\.dismiss) var dismiss
    let h: Holding
    @State private var name = ""
    @State private var url = ""
    @State private var bars = ""
    @State private var grams = ""
    @State private var paid = ""

    var isNew: Bool { !s.holdings.contains { $0.id == h.id } }

    var body: some View {
        NavigationView {
            Form {
                Section("Bar") {
                    TextField("Name (optional)", text: $name)
                    TextField("Tavex product page link", text: $url)
                        .textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
                }
                Section("Holding") {
                    TextField("Number of bars", text: $bars).keyboardType(.numberPad)
                    TextField("Grams per bar", text: $grams).keyboardType(.decimalPad)
                    TextField("Total paid (€)", text: $paid).keyboardType(.decimalPad)
                }
                if !isNew {
                    Button("Delete holding", role: .destructive) {
                        s.holdings.removeAll { $0.id == h.id }
                        dismiss()
                    }
                }
            }
            .navigationTitle(isNew ? "Add holding" : "Edit holding")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .onAppear {
                name = h.name; url = h.url; bars = String(h.bars)
                grams = h.gramsPerBar == 0 ? "" : h.gramsPerBar.formatted()
                paid = h.paid == 0 ? "" : String(h.paid)
            }
        }
    }

    func num(_ x: String) -> Double { Double(x.replacingOccurrences(of: ",", with: ".")) ?? 0 }

    func save() {
        var n = h
        n.name = name.isEmpty ? "\(grams) g gold bar" : name
        n.url = url
        n.bars = max(Int(bars) ?? 1, 1)
        n.gramsPerBar = num(grams)
        n.paid = num(paid)
        if let i = s.holdings.firstIndex(where: { $0.id == h.id }) {
            if s.holdings[i].url != url { n.buyPerBar = nil }
            s.holdings[i] = n
        } else {
            s.holdings.append(n)
        }
        dismiss()
        Task { await s.refresh() }
    }
}

func fmtDate(_ d: Date, _ p: Period) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_GB")
    switch p {
    case .d: f.dateFormat = "HH:mm"
    case .w: f.dateFormat = "EEE d MMM, HH:mm"
    case .m: f.dateFormat = "d MMM, HH:mm"
    case .y: f.dateFormat = "d MMM yyyy"
    case .all: f.dateFormat = "MMM yyyy"
    }
    return f.string(from: d)
}

struct PeriodBar: View {
    @Binding var sel: Period
    var body: some View {
        HStack {
            ForEach(Period.allCases, id: \.self) { p in
                Button { sel = p } label: {
                    Text(p.rawValue).font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(sel == p ? Color(red: 0.16, green: 0.18, blue: 0.22) : .clear)
                        .foregroundColor(sel == p ? .white : .gray)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }
}

struct DetailChartView: View {
    @EnvironmentObject var s: Store
    @State private var touch: Pt?

    var shown: Pt? { touch ?? s.detail.last }
    var change: Double? {
        guard let a = s.detail.first, let b = shown else { return nil }
        return b.v - a.v
    }

    func stat(_ title: String, _ v: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 12)).foregroundColor(.gray)
            Text(v.map { String(format: "%.2f", $0) } ?? "—").font(.system(size: 14, weight: .semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10).background(card).clipShape(RoundedRectangle(cornerRadius: 10))
    }

    var body: some View {
        ZStack {
            bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Charts").font(.headline).padding(.top, 8)
                    Picker("", selection: $s.detailGold) {
                        Text("My portfolio").tag(false)
                        Text("Gold €/g").tag(true)
                    }.pickerStyle(.segmented)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(shown.map { eur($0.v) } ?? "—").font(.system(size: 34, weight: .bold))
                        if let c = change, let first = s.detail.first {
                            Text("\(signed(c)) (\(c >= 0 ? "+" : "")\(String(format: "%.2f", first.v > 0 ? c / first.v * 100 : 0))%)")
                                .font(.system(size: 15, weight: .semibold)).foregroundColor(c >= 0 ? up : down)
                        }
                        Text(shown.map { fmtDate($0.t, s.detailPeriod) } ?? (s.detailGold ? "" : "Add a holding to see your portfolio chart"))
                            .font(.footnote).foregroundColor(.gray)
                    }

                    DetailChart(pts: s.detail, period: s.detailPeriod, note: s.detailNote, touch: $touch).frame(height: 320)
                    PeriodBar(sel: $s.detailPeriod)

                    HStack(spacing: 8) {
                        stat("Start", s.detail.first?.v)
                        stat("High", s.detail.map { $0.v }.max())
                        stat("Low", s.detail.map { $0.v }.min())
                        stat("Now", s.detail.last?.v)
                    }
                    Text("Touch and drag on the chart to see a price at any point. The portfolio line is the gold price history scaled to your current Tavex value.")
                        .font(.system(size: 12)).foregroundColor(.gray)
                }
                .padding(.horizontal, 16).padding(.bottom, 40)
            }
            .refreshable { await s.refresh() }
        }
        .onAppear { Task { await s.loadDetail() } }
    }
}

struct DetailChart: View {
    let pts: [Pt]
    let period: Period
    let note: String
    @Binding var touch: Pt?

    var body: some View {
        if pts.count < 2 {
            Text(note.isEmpty ? "Loading…" : note).font(.footnote).foregroundColor(.gray).multilineTextAlignment(.center).padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 320)
        } else {
            let vs = pts.map { $0.v }
            let lo = vs.min() ?? 0, hi = vs.max() ?? 1
            let span = Swift.max(hi - lo, 0.0001)
            let t0 = pts.first!.t.timeIntervalSince1970
            let dt = Swift.max(pts.last!.t.timeIntervalSince1970 - t0, 1)
            let col = (pts.last!.v >= pts.first!.v) ? up : down
            VStack(spacing: 6) {
                GeometryReader { g in
                    let labelW: CGFloat = 52
                    let w = g.size.width - labelW
                    let h = g.size.height
                    let point: (Pt) -> CGPoint = { p in
                        CGPoint(x: (p.t.timeIntervalSince1970 - t0) / dt * w,
                                y: h * 0.05 + (hi - p.v) / span * h * 0.9)
                    }
                    ZStack(alignment: .topLeading) {
                        ForEach(0..<3, id: \.self) { i in
                            let v = hi - span * Double(i) / 2
                            let y = h * 0.05 + (hi - v) / span * h * 0.9
                            Path { p in
                                p.move(to: CGPoint(x: 0, y: y))
                                p.addLine(to: CGPoint(x: w, y: y))
                            }.stroke(Color.white.opacity(0.08), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                            Text(String(format: "%.2f", v)).font(.system(size: 10)).foregroundColor(.gray)
                                .position(x: w + labelW / 2, y: y)
                        }
                        Path { path in
                            path.move(to: point(pts[0]))
                            for p in pts.dropFirst() { path.addLine(to: point(p)) }
                            path.addLine(to: CGPoint(x: w, y: h))
                            path.addLine(to: CGPoint(x: 0, y: h))
                            path.closeSubpath()
                        }.fill(LinearGradient(colors: [col.opacity(0.25), col.opacity(0)], startPoint: .top, endPoint: .bottom))
                        Path { path in
                            path.move(to: point(pts[0]))
                            for p in pts.dropFirst() { path.addLine(to: point(p)) }
                        }.stroke(col, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                        if let t = touch {
                            let pt = point(t)
                            Path { p in
                                p.move(to: CGPoint(x: pt.x, y: 0))
                                p.addLine(to: CGPoint(x: pt.x, y: h))
                            }.stroke(Color.white.opacity(0.5), lineWidth: 1)
                            Circle().fill(col).frame(width: 10, height: 10).position(pt)
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                let frac = Swift.min(Swift.max(v.location.x / w, 0), 1)
                                let target = t0 + Double(frac) * dt
                                touch = pts.min(by: { abs($0.t.timeIntervalSince1970 - target) < abs($1.t.timeIntervalSince1970 - target) })
                            }
                            .onEnded { _ in touch = nil }
                    )
                }
                HStack {
                    Text(fmtDate(pts.first!.t, period))
                    Spacer()
                    Text(fmtDate(pts[pts.count / 2].t, period))
                    Spacer()
                    Text(fmtDate(pts.last!.t, period))
                }
                .font(.system(size: 10)).foregroundColor(.gray).padding(.trailing, 52)
            }
        }
    }
}

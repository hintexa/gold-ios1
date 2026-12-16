import SwiftUI
import WebKit

struct Pt { let t: Date; let v: Double }

struct Holding: Codable, Identifiable {
    var id = UUID()
    var name: String
    var url: String
    var bars: Int
    var gramsPerBar: Double
    var paid: Double
    var buyPerBar: Double? = nil
    var grams: Double { Double(bars) * gramsPerBar }
    var value: Double? { buyPerBar.map { $0 * Double(bars) } }
}

enum Period: String, CaseIterable {
    case d = "1D", w = "1W", m = "1M", y = "1Y", all = "Max"
    var query: (String, String) {
        switch self {
        case .d: return ("1d", "5m")
        case .w: return ("5d", "15m")
        case .m: return ("1mo", "1h")
        case .y: return ("1y", "1d")
        case .all: return ("max", "1wk")
        }
    }
}

/// Opens the Tavex page in a hidden browser on the phone and reads the "We buy" price.
@MainActor
final class TavexReader: NSObject, WKNavigationDelegate {
    private let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 800))
    private var cont: CheckedContinuation<Void, Never>?

    override init() {
        super.init()
        web.navigationDelegate = self
    }

    private let js = #"""
    (function(){
      var all = document.querySelectorAll('*');
      for (var i=0;i<all.length;i++){
        var e = all[i];
        if (e.children.length===0 && e.textContent.trim()==='Купуваме'){
          var p = e.parentElement;
          for (var k=0;k<4 && p;k++){
            var m = p.textContent.replace(/\s+/g,' ').match(/Купуваме\s*([0-9 .,]+)\s*€/);
            if (m) return m[1];
            p = p.parentElement;
          }
        }
      }
      return null;
    })()
    """#

    private func parse(_ s: String) -> Double? {
        var t = s.filter { "0123456789.,".contains($0) }
        if t.contains(",") {
            t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        }
        return Double(t)
    }

    func buyPrice(_ link: String) async -> Double? {
        guard let u = URL(string: link) else { return nil }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            cont = c
            web.load(URLRequest(url: u))
        }
        for _ in 0..<8 {
            if let r = try? await web.evaluateJavaScript(js), let s = r as? String, let d = parse(s) { return d }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { cont?.resume(); cont = nil }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { cont?.resume(); cont = nil }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { cont?.resume(); cont = nil }
}

var yahooError = ""

func parseYahoo(_ data: Data) -> [Pt]? {
    guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let res = ((j["chart"] as? [String: Any])?["result"] as? [[String: Any]])?.first,
          let ts = res["timestamp"] as? [Double],
          let q = ((res["indicators"] as? [String: Any])?["quote"] as? [[String: Any]])?.first,
          let cl = q["close"] as? [Any] else { return nil }
    var out: [Pt] = []
    for (i, t) in ts.enumerated() where i < cl.count {
        if let c = cl[i] as? Double { out.append(Pt(t: Date(timeIntervalSince1970: t), v: c)) }
    }
    return out
}

func yahoo(_ sym: String, _ range: String, _ interval: String) async -> [Pt] {
    for host in ["query1", "query2"] {
        guard let u = URL(string: "https://\(host).finance.yahoo.com/v8/finance/chart/\(sym)?range=\(range)&interval=\(interval)") else { continue }
        var req = URLRequest(url: u)
        req.timeoutInterval = 20
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let code = (resp as? HTTPURLResponse)?.statusCode, code != 200 {
                yahooError = "Yahoo returned HTTP \(code)"
                continue
            }
            guard let pts = parseYahoo(data), pts.count > 1 else {
                yahooError = "Yahoo sent no data for \(sym)"
                continue
            }
            return pts
        } catch {
            yahooError = "network error: \(error.localizedDescription)"
        }
    }
    return []
}

func usdToEur() async -> Double? {
    guard let u = URL(string: "https://api.frankfurter.dev/v1/latest?base=USD&symbols=EUR"),
          let (d, _) = try? await URLSession.shared.data(from: u),
          let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
          let r = (j["rates"] as? [String: Any])?["EUR"] as? Double else { return nil }
    return r
}

@MainActor
final class Store: ObservableObject {
    @Published var holdings: [Holding] = [] { didSet { save() } }
    @Published var period: Period = .d { didSet { Task { await loadChart() } } }
    @Published var chart: [Pt] = []
    @Published var detailPeriod: Period = .w { didSet { Task { await loadDetail() } } }
    @Published var detailGold = false { didSet { Task { await loadDetail() } } }
    @Published var detail: [Pt] = []
    @Published var chartNote = ""
    @Published var detailNote = ""
    @Published var status = ""
    @Published var updated: Date?
    private var snaps: [Pt] = []
    private let reader = TavexReader()

    init() {
        if let d = UserDefaults.standard.data(forKey: "holdings"),
           let h = try? JSONDecoder().decode([Holding].self, from: d) { holdings = h }
        if let a = UserDefaults.standard.array(forKey: "snaps") as? [[Double]] {
            snaps = a.compactMap { $0.count == 2 ? Pt(t: Date(timeIntervalSince1970: $0[0]), v: $0[1]) : nil }
        }
        Task { await refresh() }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(holdings) { UserDefaults.standard.set(d, forKey: "holdings") }
    }

    private func saveSnaps() {
        UserDefaults.standard.set(snaps.map { [$0.t.timeIntervalSince1970, $0.v] }, forKey: "snaps")
    }

    var priced: [Holding] { holdings.filter { $0.value != nil } }
    var total: Double { priced.compactMap { $0.value }.reduce(0, +) }
    var paid: Double { priced.reduce(0) { $0 + $1.paid } }
    var result: Double { total - paid }
    var resultPct: Double { paid > 0 ? result / paid * 100 : 0 }

    func refresh() async {
        guard !holdings.isEmpty else { status = ""; chart = []; return }
        status = "Updating…"
        var failed = 0
        for i in holdings.indices {
            guard i < holdings.count else { break }
            if let p = await reader.buyPrice(holdings[i].url) {
                if i < holdings.count { holdings[i].buyPerBar = p }
            } else { failed += 1 }
        }
        updated = Date()
        status = failed > 0 ? "Couldn’t read the Tavex price for \(failed) holding(s). Showing the last saved price." : ""
        if total > 0, snaps.last.map({ Date().timeIntervalSince($0.t) > 300 }) ?? true {
            snaps.append(Pt(t: Date(), v: total))
            if snaps.count > 1500 { snaps.removeFirst(snaps.count - 1500) }
            saveSnaps()
        }
        await loadChart()
        await loadDetail()
    }

    func eurGram(_ p: Period) async -> [Pt] {
        let (r, iv) = p.query
        var gold: [Pt] = []
        for sym in ["XAUUSD=X", "GC=F"] {
            gold = await yahoo(sym, r, iv)
            if !gold.isEmpty { break }
        }
        guard !gold.isEmpty else { return [] }
        var fx = await yahoo("EURUSD=X", r, iv)
        if fx.isEmpty, let eurPerUsd = await usdToEur(), eurPerUsd > 0 {
            fx = [Pt(t: gold[0].t, v: 1 / eurPerUsd)]
        }
        guard !fx.isEmpty else { return [] }
        var out: [Pt] = []
        var j = 0
        var rate = fx[0].v
        for q in gold {
            while j < fx.count && fx[j].t <= q.t { rate = fx[j].v; j += 1 }
            if rate > 0 { out.append(Pt(t: q.t, v: q.v / rate / 31.1034768)) }
        }
        return out
    }

    func portfolio(_ p: Period) async -> ([Pt], String) {
        let g = priced.reduce(0) { $0 + $1.grams }
        guard g > 0, total > 0 else { return ([], "Add a holding and wait for its Tavex price to load.") }
        let e = await eurGram(p)
        if let last = e.last {
            let k = total / (g * last.v)
            return (e.map { Pt(t: $0.t, v: $0.v * g * k) }, "")
        }
        let days: Double
        switch p {
        case .d: days = 1
        case .w: days = 7
        case .m: days = 30
        case .y: days = 365
        case .all: days = 36500
        }
        let cutoff = Date().addingTimeInterval(-days * 86400)
        let saved = snaps.filter { $0.t >= cutoff }
        return (saved, "Gold price history couldn’t be loaded (\(yahooError)). Showing your saved values instead; the line builds up each time you open the app.")
    }

    func loadChart() async {
        let r = await portfolio(period)
        chart = r.0
        chartNote = r.1
    }

    func loadDetail() async {
        if detailGold {
            let e = await eurGram(detailPeriod)
            detail = e
            detailNote = e.isEmpty ? "Gold price history couldn’t be loaded (\(yahooError)). Pull down to try again." : ""
        } else {
            let r = await portfolio(detailPeriod)
            detail = r.0
            detailNote = r.1
        }
    }
}

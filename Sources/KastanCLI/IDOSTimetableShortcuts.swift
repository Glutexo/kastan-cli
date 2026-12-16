import Foundation
import Kastan

/// The order within each timetable controls how shortcuts appear in help and timetable lists.
/// List Czech spellings here. The lookup also accepts them without diacritics.
/// Multiword cities accept initials with and without connecting words. Established codes take
/// precedence for KV (Karlovy Vary), KO (Kolín) and ML (Mariánské Lázně).
enum IDOSTimetableShortcuts {
    static let byIdentifier = [
        "vlaky": ["v", "t"],
        "autobusy": ["a", "b"],
        "vlakyautobusy": ["va", "av", "tb", "bt"],
        "vlakyautobusymhdvse": ["vše", "all"],
        "pid": ["praha", "pha"],
        "idsjmk": ["jmk", "brno", "bm"],

        // Aš already has the two-letter identifier "as".
        "adamov": ["ad"],
        "benesov": ["bn"],
        "bilina": ["bí"],
        "blansko": ["bk"],
        "bruntal": ["br"],
        "bystrice": ["bnp", "bp"],
        "breclav": ["bv"],
        "ceskalipa": ["čl"],
        "ceskebudejovice": ["čb"],
        "ceskykrumlov": ["čk"],
        "ceskytesin": ["čt"],
        "decin": ["dč"],
        "domazlice": ["do"],
        "duchcov": ["du"],
        "dvurkralove": ["dknl", "dkl"],
        "frydekmistek": ["fm"],
        "havirov": ["ha", "hav"],
        "havlickuvbrod": ["hb"],
        "hodonin": ["ho"],
        "hradeckralove": ["hk"],
        "hranice": ["hr"],
        "cheb": ["ch"],
        "chomutov": ["cv"],
        "chrudim": ["cr"],
        "jablonec": ["jn", "jnn"],
        "jachymov": ["já"],
        "jicin": ["jč"],
        "jihlava": ["ji"],
        "jindrichuvhradec": ["jh"],
        "kadan": ["kad"],
        "karlovyvary": ["kv"],
        "karvina": ["ka", "ki"],
        "kladno": ["kl"],
        "klasterecnadohri": ["klá", "kno"],
        "klatovy": ["kt"],
        "kolin": ["ko"],
        "kostelecnadorlici": ["kos", "kno"],
        "kralupy": ["knv"],
        "krnov": ["kr"],
        "kromeriz": ["km"],
        "kutnahora": ["kh"],
        "kyjov": ["kyj"],
        "liberec": ["lb"],
        "litomerice": ["lt"],
        "litomysl": ["lit"],
        "louny": ["ln"],
        "lovosice": ["lov"],
        "marianskelazne": ["ml"],
        "milevsko": ["mil"],
        "mladaboleslav": ["mb"],
        "most": ["mo", "mal"],
        "nachod": ["ná"],
        "novemestonamorave": ["nmnm", "nmm"],
        "novyjicin": ["nj"],
        "olomouc": ["ol"],
        "opava": ["op"],
        "orlova": ["or"],
        "ostrava": ["ov", "ova"],
        "ostrov": ["os"],
        "pardubice": ["pu", "pce"],
        "pelhrimov": ["pe"],
        "pisek": ["pí"],
        "plzen": ["pm", "plz"],
        "policka": ["pol"],
        "prostejov": ["pv"],
        "prelouc": ["přl"],
        "prerov": ["př"],
        "pribram": ["pb"],
        "rokycany": ["ro"],
        "roudnice": ["rnl", "rl"],
        "rychnov": ["rk", "rnk"],
        "ricany": ["ří"],
        "slany": ["sl"],
        "sokolov": ["so"],
        "strakonice": ["st"],
        "stribro": ["stř"],
        "studenka": ["stu"],
        "spindleruvmlyn": ["šm"],
        "sumperk": ["šu"],
        "tabor": ["tá"],
        "tachov": ["tc"],
        "teplice": ["tp"],
        "trutnov": ["tu"],
        "trebic": ["tř"],
        "trinec": ["tři"],
        "turnov": ["tur"],
        "tynistenadorlici": ["tno", "to"],
        "uherskehradiste": ["uh"],
        "ustinadlabem": ["únl", "úl"],
        "ustinadorlici": ["úno", "úo"],
        "valasskemezirici": ["val", "vm"],
        "varnsdorf": ["var"],
        "velkemezirici": ["vel", "vm"],
        "vimperk": ["vim"],
        "vlasim": ["vla"],
        "vrchlabi": ["vr"],
        "vsetin": ["vs"],
        "vyskov": ["vy"],
        "zabreh": ["záb"],
        "zlin": ["zl", "zao", "zo"],
        "znojmo": ["zn"],
        "zatec": ["žat"],
        "zdarnadsazavou": ["žr", "žns", "žs"],
    ]

    /// Keep every match for shared initials so the CLI can offer a stable choice of cities.
    private static let byShortcut: [String: [String]] = {
        var index: [String: [String]] = [:]
        for (identifier, shortcuts) in byIdentifier.sorted(by: { $0.key < $1.key }) {
            for shortcut in shortcuts {
                index[key(shortcut), default: []].append(identifier)
            }
        }
        return index
    }()

    static func identifiers(for value: String) -> [String] {
        byShortcut[key(value)] ?? []
    }

    /// Match word beginnings in catalog order, with or without connecting words such as "nad".
    /// A city can be entered on its own or with the published MHD or Urban Public Transport label.
    static func matchingNames(_ value: String, in catalog: [TransitTimetable]) -> [TransitTimetable] {
        func words(in text: String) -> [Substring] {
            key(text).split { $0.isWhitespace || "+/-.".contains($0) }
        }

        let terms = words(in: value)
        guard let first = terms.first else { return [] }
        let czech = Localization(language: .czech)
        let cityPrefix = "Urban Public Transport "

        func matches(_ name: String) -> Bool {
            let words = words(in: name)
            func startsWithTerms(_ words: [Substring]) -> Bool {
                words.starts(with: terms) { word, term in word.hasPrefix(term) }
            }
            return startsWithTerms(words) || startsWithTerms(words.filter { !["nad", "na", "n", "a"].contains($0) })
        }

        return catalog.filter { timetable in
            let name = timetable.displayName
            if name.hasPrefix(cityPrefix), first != "mhd", first != "urban" {
                return matches(String(name.dropFirst(cityPrefix.count)))
            }
            return matches(czech.timetableName(timetable)) || matches(name)
        }
    }

    private static func key(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "cs_CZ"))
    }
}

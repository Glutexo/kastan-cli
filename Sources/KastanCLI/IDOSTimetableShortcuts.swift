import Foundation

/// The order within each timetable controls how shortcuts appear in help and timetable lists.
/// Multiword cities accept initials with and without connecting words. Established codes take
/// precedence for KV (Karlovy Vary), KO (Kolín) and ML (Mariánské Lázně).
enum IDOSTimetableShortcuts {
    static let byIdentifier = [
        "vlaky": ["v", "t"],
        "autobusy": ["a", "b"],
        "vlakyautobusy": ["va", "av", "tb", "bt"],
        "vlakyautobusymhdvse": ["vše", "all"],
        "pid": ["praha", "pha"],
        "idsjmk": ["brno", "bm", "jmk"],

        // Aš already has the two-letter identifier "as".
        "adamov": ["ad"],
        "benesov": ["bn"],
        "bilina": ["bi"],
        "blansko": ["bk"],
        "bruntal": ["br"],
        "bystrice": ["bnp", "bp"],
        "breclav": ["bv"],
        "ceskalipa": ["čl"],
        "ceskebudejovice": ["čb"],
        "ceskykrumlov": ["čk"],
        "ceskytesin": ["čt"],
        "decin": ["dc"],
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
        "jicin": ["jc"],
        "jihlava": ["ji"],
        "jindrichuvhradec": ["jh"],
        "kadan": ["kad"],
        "karlovyvary": ["kv"],
        "karvina": ["ka", "ki"],
        "kladno": ["kl"],
        "klasterecnadohri": ["kla", "kno"],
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
        "nachod": ["na"],
        "novemestonamorave": ["nmnm", "nmm"],
        "novyjicin": ["nj"],
        "olomouc": ["ol"],
        "opava": ["op"],
        "orlova": ["or"],
        "ostrava": ["ov", "ova"],
        "ostrov": ["os"],
        "pardubice": ["pu", "pce"],
        "pelhrimov": ["pe"],
        "pisek": ["pi"],
        "plzen": ["pm", "plz"],
        "policka": ["pol"],
        "prostejov": ["pv"],
        "prelouc": ["přl"],
        "prerov": ["pr"],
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
        "sumperk": ["su"],
        "tabor": ["ta"],
        "tachov": ["tc"],
        "teplice": ["tp"],
        "trutnov": ["tu"],
        "trebic": ["tr"],
        "trinec": ["tri"],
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
        "zdarnadsazavou": ["zr", "žns", "žs"],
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

    private static func key(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "cs_CZ"))
    }
}

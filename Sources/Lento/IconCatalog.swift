import AppKit
import SwiftUI

/// The SF Symbols offered for collections and smart feeds, grouped, with words to search by.
/// Each entry is "symbol" or "symbol|extra search words". Symbols this Mac doesn't have are dropped.
enum IconCatalog {
    struct Group: Identifiable { let id: String; let icons: [Icon] }
    struct Icon: Hashable { let symbol: String; let words: String }

    static let raw: [(String, [String])] = [
        ("Reading & news", [
            "book|read novel poem poetry literature", "book.closed|read novel", "books.vertical|library shelf reading",
            "book.pages|read pages", "text.book.closed|read", "magazine|journal periodical", "newspaper|news press daily",
            "newspaper.circle|news", "doc.text|article document essay", "doc.richtext|article", "doc.plaintext|text",
            "text.quote|quote poem poetry citation", "quote.opening|quote poem", "quote.bubble|quote speech",
            "character.book.closed|dictionary language", "textformat|type font writing", "pencil|write writing poem draft",
            "pencil.line|write", "highlighter|study", "bookmark|saved later", "bookmark.circle|saved", "tray|inbox",
            "tray.full|inbox", "archivebox|archive old", "folder|folder", "rectangle.stack|stack", "list.bullet|list",
            "text.alignleft|text", "signature|sign author", "envelope|mail letter newsletter", "envelope.open|mail newsletter",
            "paperplane|send newsletter", "megaphone|announcement press", "antenna.radiowaves.left.and.right|broadcast radio",
            "dot.radiowaves.left.and.right|rss feed broadcast", "globe|world international web", "network|web internet",
            "link|link web", "at|email",
        ]),
        ("Tech", [
            "laptopcomputer|computer mac", "desktopcomputer|computer imac", "display|screen monitor", "iphone|phone mobile",
            "ipad|tablet", "applewatch|watch", "keyboard|type", "computermouse|mouse", "cpu|chip hardware processor",
            "memorychip|hardware ram", "server.rack|server cloud hosting", "externaldrive|disk storage", "internaldrive|disk",
            "terminal|code shell command", "chevron.left.forwardslash.chevron.right|code html dev programming",
            "curlybraces|code programming json", "swift|swift apple code", "hammer|build tools", "wrench.and.screwdriver|tools fix",
            "gearshape|settings config", "gearshape.2|settings engineering", "cube|3d package", "shippingbox|package release",
            "puzzlepiece|plugin extension", "ladybug|bug debug", "ant|bug", "lock|security privacy", "lock.shield|security",
            "key|security password", "checkmark.shield|security safe", "wifi|network internet", "antenna.radiowaves.left.and.right|radio",
            "cloud|cloud", "icloud|cloud apple", "bolt.horizontal|connection", "cable.connector|hardware", "printer|print",
            "camera.aperture|photo lens", "qrcode|code", "barcode|code", "sparkles|ai magic new", "wand.and.stars|ai magic",
            "brain|ai ml thinking", "brain.head.profile|ai psychology mind", "atom|science physics react",
        ]),
        ("Science", [
            "flask|chemistry lab science", "testtube.2|lab science biology", "atom|physics science", "function|math",
            "sum|math", "x.squareroot|math", "percent|math stats", "chart.bar|stats data", "chart.line.uptrend.xyaxis|stats growth data",
            "chart.pie|stats data", "waveform.path.ecg|health heart science", "microbe|biology virus", "allergens|biology",
            "dna|biology genetics", "pills|medicine health", "stethoscope|health doctor", "cross.case|health medicine",
            "binoculars|explore observe", "scope|aim target", "globe.americas|earth geography", "globe.europe.africa|earth",
            "globe.asia.australia|earth", "moon.stars|space astronomy night", "sparkle|star", "star.circle|star",
            "sun.max|sun weather", "thermometer.medium|temperature climate", "magnifyingglass|research search", "lightbulb|idea",
            "graduationcap|school education university", "studentdesk|school", "backpack|school", "ruler|measure", "compass.drawing|geometry",
            "tortoise|slow nature", "hare|fast nature", "fossil.shell|history",
        ]),
        ("Design & art", [
            "paintbrush|art design paint", "paintbrush.pointed|art", "paintpalette|art color design", "pencil.and.ruler|design",
            "pencil.tip|draw", "scribble|draw sketch", "scribble.variable|draw", "lasso|select", "eyedropper|color",
            "swatchpalette|color design", "photo|picture image photography", "photo.on.rectangle|gallery", "photo.artframe|art gallery museum",
            "camera|photo photography", "camera.macro|nature photo", "film|movie cinema", "theatermasks|theatre drama",
            "theatermask.and.paintbrush|arts culture", "square.on.circle|shapes design", "circle.hexagongrid|pattern", "rectangle.3.group|layout",
            "rectangle.split.3x3|grid layout", "text.below.photo|caption", "crop|photo edit", "wand.and.rays|magic edit",
            "cube.transparent|3d", "rotate.3d|3d", "building.columns|museum culture history government", "sparkles|new",
        ]),
        ("Music & media", [
            "music.note|music song", "music.note.list|playlist music", "music.mic|singing podcast", "guitars|music guitar",
            "pianokeys|music piano", "music.quarternote.3|music", "headphones|listen podcast music", "hifispeaker|audio speaker",
            "radio|radio", "mic|podcast audio", "waveform|audio sound podcast", "play.circle|video play", "play.rectangle|video youtube",
            "film.stack|movies", "tv|television shows", "sparkles.tv|streaming", "video|video camera", "popcorn|movie cinema",
            "gamecontroller|games gaming", "dice|games board", "puzzlepiece.extension|puzzle", "ticket|event tickets", "party.popper|party celebrate",
        ]),
        ("Food & drink", [
            "fork.knife|food restaurant eat", "fork.knife.circle|food", "cup.and.saucer|coffee tea cafe", "mug|coffee tea",
            "takeoutbag.and.cup.and.straw|food takeout", "wineglass|wine drink", "birthday.cake|cake baking", "carrot|vegetable food",
            "leaf|vegan green", "fish|fish seafood", "frying.pan|cooking", "stove|cooking kitchen", "refrigerator|kitchen",
            "cart|shopping groceries", "basket|shopping", "bag|shopping", "waterbottle|drink",
        ]),
        ("Travel & places", [
            "airplane|travel flight", "airplane.departure|travel", "car|car drive auto", "car.side|car", "bus|transit",
            "tram|transit", "train.side.front.car|train", "bicycle|bike cycling", "scooter|scooter", "sailboat|boat sailing",
            "ferry|boat", "fuelpump|car gas", "map|map travel", "mappin|place location", "mappin.and.ellipse|location",
            "location|location", "signpost.right|direction", "suitcase|travel luggage", "suitcase.rolling|travel",
            "tent|camping outdoors", "house|home", "building.2|city office", "building|building", "storefront|shop store",
            "tree.circle|park", "mountain.2|mountains hiking outdoors", "beach.umbrella|beach holiday", "globe.desk|world",
            "building.columns|city", "flag|flag country", "flag.checkered|race finish",
        ]),
        ("Nature & weather", [
            "leaf|nature plant", "leaf.circle|nature", "tree|tree nature forest", "camera.macro|flower", "laurel.leading|award nature",
            "pawprint|pets animals dog cat", "dog|dog pets", "cat|cat pets", "bird|bird", "fish|fish", "ladybug|insect",
            "lizard|reptile", "hare|rabbit", "tortoise|turtle", "teddybear|toys kids", "sun.max|sun sunny", "sun.horizon|sunrise",
            "moon|night moon", "moon.stars|night sky", "cloud|cloud weather", "cloud.rain|rain weather", "cloud.bolt|storm",
            "cloud.snow|snow winter", "snowflake|snow winter cold", "wind|wind weather", "tornado|storm", "flame|fire hot trending",
            "drop|water", "humidity|weather", "rainbow|rainbow pride", "sparkles|stars", "mountain.2|mountains", "water.waves|sea ocean",
            "globe.americas|earth",
        ]),
        ("Sports & games", [
            "sportscourt|sports", "soccerball|football soccer", "basketball|basketball", "football|american football",
            "baseball|baseball", "tennis.racket|tennis", "volleyball|volleyball", "tennisball|tennis", "figure.run|running fitness",
            "figure.walk|walking", "figure.hiking|hiking", "figure.yoga|yoga", "figure.strengthtraining.traditional|gym fitness",
            "figure.pool.swim|swimming", "figure.outdoor.cycle|cycling", "figure.skiing.downhill|skiing", "figure.surfing|surf",
            "dumbbell|gym fitness", "trophy|win award", "medal|award", "flag.checkered|race formula", "gamecontroller|games",
            "dice|games", "suit.spade|cards", "suit.heart|cards", "flag.2.crossed|competition",
        ]),
        ("People", [
            "person|person people", "person.2|people friends team", "person.3|group team community", "person.crop.circle|profile",
            "person.crop.square|profile", "person.bubble|talk interview", "person.wave.2|hello", "figure.2.and.child.holdinghands|family",
            "figure.and.child.holdinghands|family parent", "figure.child|kids", "person.badge.key|admin", "bubble.left|chat conversation",
            "bubble.left.and.bubble.right|chat discussion forum", "message|messages", "quote.bubble|quote", "hand.thumbsup|like",
            "hand.raised|hello stop", "hands.clap|applause", "heart|love favorite", "heart.circle|love", "face.smiling|happy fun",
            "eyes|watch look", "ear|listen", "brain.head.profile|mind psychology", "figure.mind.and.body|wellness mindfulness",
        ]),
        ("Business & money", [
            "briefcase|work business job", "building.2|office company", "chart.line.uptrend.xyaxis|growth stocks finance",
            "chart.bar.xaxis|stats", "dollarsign|money finance dollar", "dollarsign.circle|money", "eurosign|money euro",
            "sterlingsign|money pound", "yensign|money yen", "bitcoinsign|crypto money", "banknote|money cash", "creditcard|money payment",
            "wallet.bifold|money wallet", "cart|shopping commerce", "bag|shopping", "tag|price sale", "gift|gift present",
            "signature|contract", "doc.text.magnifyingglass|research report", "calendar|calendar events", "clock|time",
            "hourglass|time wait", "alarm|alarm", "timer|timer", "list.clipboard|tasks", "checklist|tasks todo",
            "checkmark.seal|verified approved", "target|goals", "flag|goal milestone", "lightbulb|ideas startup", "megaphone|marketing",
            "scalemass|law balance", "building.columns|government law bank",
        ]),
        ("Health", [
            "heart|health love", "heart.text.square|health", "waveform.path.ecg|heart health", "cross|medical",
            "cross.case|first aid", "pills|medicine", "syringe|vaccine medicine", "bandage|health", "stethoscope|doctor",
            "lungs|breathing health", "brain|mind", "bed.double|sleep", "zzz|sleep", "figure.mind.and.body|wellness yoga",
            "figure.walk|exercise", "drop|water hydration", "leaf|healthy", "allergens|allergy",
        ]),
        ("Home", [
            "house|home", "house.lodge|cabin", "sofa|living room", "chair.lounge|relax", "bed.double|bedroom",
            "lamp.desk|lamp", "lightbulb|light", "fan|fan", "washer|laundry", "shower|bath", "bathtub|bath", "fireplace|cozy",
            "sink|kitchen", "door.left.hand.open|door", "key|keys", "spigot|garden water", "tree|garden", "hammer|diy",
            "screwdriver|diy", "paintbrush|decor", "powerplug|electric", "bolt|energy electric", "solar.panel|energy solar",
            "leaf.arrow.triangle.circlepath|recycle", "trash|trash",
        ]),
        ("Objects", [
            "bell|notifications", "tag|tag label", "pin|pinned", "paperclip|attachment", "scissors|cut", "lock|lock",
            "key|key", "gift|gift", "crown|best king", "graduationcap|school", "eyeglasses|reading glasses", "umbrella|rain",
            "bag|bag", "backpack|bag", "briefcase|work", "flashlight.on.fill|light", "binoculars|look", "magnifyingglass|search",
            "clock|time", "hourglass|time", "camera|camera", "gamecontroller|games", "headphones|audio", "lightbulb|idea",
            "puzzlepiece|puzzle", "trophy|trophy", "medal|medal", "balloon|party", "shippingbox|box", "cube|cube",
            "die.face.5|dice", "wrench.adjustable|tool", "paperplane|send", "envelope|mail", "phone|call", "tshirt|clothes fashion",
            "shoe|shoes fashion", "comb|beauty", "sunglasses|summer style",
        ]),
        ("Symbols & shapes", [
            "star|favorite", "star.fill|favorite", "heart.fill|love", "bolt|fast energy", "bolt.fill|fast", "flame|hot trending",
            "flame.fill|hot", "sparkle|new", "sparkles|new magic", "circle|circle", "circle.fill|dot", "square|square",
            "triangle|triangle", "diamond|diamond", "hexagon|hexagon", "seal|badge", "shield|protect", "checkmark.circle|done",
            "xmark.circle|no", "exclamationmark.triangle|warning", "questionmark.circle|question", "info.circle|info",
            "plus.circle|add", "number|number hash", "infinity|forever", "arrow.triangle.2.circlepath|sync repeat",
            "arrow.up.right|trend up", "arrow.up.circle|up", "location.north|direction", "asterisk|asterisk",
            "command|mac", "option|mac", "peacesign|peace", "rosette|award", "laurel.leading|award", "moon.fill|night",
            "sun.max.fill|day", "smallcircle.filled.circle|target", "circle.grid.cross|grid", "square.grid.2x2|grid apps",
        ]),
    ]

    /// Built once, off the main thread on first use; every symbol checked against this Mac.
    static let groups: [Group] = raw.map { name, entries in  // name is the section title
        var seen = Set<String>()
        let icons = entries.compactMap { entry -> Icon? in
            let parts = entry.split(separator: "|", maxSplits: 1).map(String.init)
            let s = parts[0]
            guard seen.insert(s).inserted, NSImage(systemSymbolName: s, accessibilityDescription: nil) != nil else { return nil }
            let words = (parts.count > 1 ? parts[1] : "") + " " + s.replacingOccurrences(of: ".", with: " ")
            return Icon(symbol: s, words: words.lowercased())
        }
        return Group(id: name, icons: icons)
    }

    static var count: Int { Set(groups.flatMap { $0.icons.map(\.symbol) }).count }

    /// Groups filtered by the typed words (every word must match); a typed valid symbol name not in the list shows too.
    static func search(_ q: String) -> [Group] {
        let words = q.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return groups }
        var seen = Set<String>()
        var hits: [Icon] = []
        for g in groups { for i in g.icons where words.allSatisfy({ i.words.contains($0) }) && seen.insert(i.symbol).inserted { hits.append(i) } }
        let typed = q.trimmingCharacters(in: .whitespaces).lowercased()
        if !seen.contains(typed), NSImage(systemSymbolName: typed, accessibilityDescription: nil) != nil {
            hits.insert(Icon(symbol: typed, words: typed), at: 0)
        }
        return hits.isEmpty ? [] : [Group(id: "Results", icons: hits)]
    }
}

/// Search field plus a scrolling, sectioned grid of icons. Used by the collection window and the smart feed popover.
struct IconBrowser: View {
    @Environment(\.theme) var t
    let selected: String
    let columns: Int
    let height: CGFloat
    let onPick: (String) -> Void
    @State var query = ""

    var body: some View {
        let groups = IconCatalog.search(query)
        VStack(alignment: .leading, spacing: Tok.Space.s2) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(t.icon(Tok.Icon.inline)).foregroundStyle(t.p.textFaint)
                TextField("Search \(IconCatalog.count) icons — try “poem”, “money”, “code”", text: $query)
                    .textFieldStyle(.plain).font(t.font(Tok.Typo.control)).foregroundStyle(t.p.text)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(t.p.textFaint) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, t.s(9)).frame(height: t.s(28))
            .background(t.p.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            ScrollView {
                LazyVStack(alignment: .leading, spacing: Tok.Space.s2, pinnedViews: [.sectionHeaders]) {
                    if groups.isEmpty {
                        Text("No icon matches “\(query)”. Try another word.")
                            .font(t.font(Tok.Typo.small)).foregroundStyle(t.p.textMuted).padding(.vertical, Tok.Space.s3)
                    }
                    ForEach(groups) { g in
                        Section {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: columns), spacing: 2) {
                                ForEach(g.icons, id: \.symbol) { i in
                                    IconCell(symbol: i.symbol, on: i.symbol == selected) { onPick(i.symbol) }
                                }
                            }
                        } header: {
                            Text(g.id).font(t.font(Tok.Typo.small, .medium)).foregroundStyle(t.p.textFaint)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3)
                                .background(t.p.bgElev)
                        }
                    }
                }
            }
            .frame(height: height)
            .scrollIndicators(.automatic)
        }
    }
}

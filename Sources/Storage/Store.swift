// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import ReaderCore

/// All persistence. Synchronous and fast; safe to call from any thread.
public final class FeedStore: @unchecked Sendable {
    public let db: Database
    public private(set) var unsortedID: Int64 = 0

    public static func inMemory() throws -> FeedStore { try FeedStore(path: ":memory:") }

    public init(path: String) throws {
        db = try Database(path: path)
        try migrate()
        unsortedID = try db.scalarInt("SELECT id FROM collections WHERE is_system = 1 LIMIT 1")
    }

    // MARK: Schema

    private func migrate() throws {
        if db.userVersion < 1 {
            try db.execute("""
            CREATE TABLE IF NOT EXISTS collections(
              id INTEGER PRIMARY KEY, name TEXT NOT NULL, icon TEXT NOT NULL DEFAULT 'folder',
              parent_id INTEGER REFERENCES collections(id) ON DELETE CASCADE,
              sort INTEGER NOT NULL DEFAULT 0, collapsed INTEGER NOT NULL DEFAULT 0,
              is_system INTEGER NOT NULL DEFAULT 0, retention_days INTEGER);
            CREATE TABLE IF NOT EXISTS feeds(
              id INTEGER PRIMARY KEY, url TEXT NOT NULL, site_url TEXT, title TEXT NOT NULL DEFAULT '',
              description TEXT, icon_url TEXT,
              collection_id INTEGER NOT NULL REFERENCES collections(id),
              note TEXT, full_text INTEGER NOT NULL DEFAULT 0, subscribed_at REAL NOT NULL,
              last_fetched_at REAL, last_posted_at REAL, last_opened_at REAL,
              failing_since REAL, last_error TEXT, etag TEXT, last_modified TEXT, removed_at REAL);
            CREATE TABLE IF NOT EXISTS articles(
              id INTEGER PRIMARY KEY, feed_id INTEGER NOT NULL REFERENCES feeds(id) ON DELETE CASCADE,
              guid TEXT NOT NULL, url TEXT, title TEXT NOT NULL DEFAULT '', author TEXT,
              preview TEXT NOT NULL DEFAULT '', content TEXT NOT NULL DEFAULT '',
              full_content TEXT, full_fetched_at REAL,
              published_at REAL NOT NULL, received_at REAL NOT NULL,
              read INTEGER NOT NULL DEFAULT 0, read_at REAL, opened_at REAL,
              starred INTEGER NOT NULL DEFAULT 0, enclosure_url TEXT, enclosure_type TEXT,
              word_count INTEGER NOT NULL DEFAULT 0,
              UNIQUE(feed_id, guid));
            CREATE INDEX IF NOT EXISTS articles_date ON articles(published_at DESC);
            CREATE INDEX IF NOT EXISTS articles_feed ON articles(feed_id, published_at DESC);
            CREATE TABLE IF NOT EXISTS tags(id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE);
            CREATE TABLE IF NOT EXISTS feed_tags(
              feed_id INTEGER NOT NULL REFERENCES feeds(id) ON DELETE CASCADE,
              tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE, PRIMARY KEY(feed_id, tag_id));
            CREATE TABLE IF NOT EXISTS article_tags(
              article_id INTEGER NOT NULL REFERENCES articles(id) ON DELETE CASCADE,
              tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE, PRIMARY KEY(article_id, tag_id));
            CREATE TABLE IF NOT EXISTS feed_stats(
              feed_id INTEGER NOT NULL REFERENCES feeds(id) ON DELETE CASCADE, day INTEGER NOT NULL,
              received INTEGER NOT NULL DEFAULT 0, opened INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(feed_id, day));
            CREATE VIRTUAL TABLE IF NOT EXISTS articles_fts USING fts5(
              title, body, meta, tokenize = 'unicode61 remove_diacritics 2');
            CREATE TRIGGER IF NOT EXISTS articles_fts_delete AFTER DELETE ON articles BEGIN
              DELETE FROM articles_fts WHERE rowid = old.id;
            END;
            CREATE TABLE IF NOT EXISTS smart_feeds(
              id INTEGER PRIMARY KEY, name TEXT NOT NULL, icon TEXT NOT NULL DEFAULT 'sparkle.magnifyingglass',
              rule TEXT NOT NULL, sort INTEGER NOT NULL DEFAULT 0, notify INTEGER NOT NULL DEFAULT 0,
              last_seen_id INTEGER NOT NULL DEFAULT 0);
            CREATE TABLE IF NOT EXISTS ai_cache(
              article_id INTEGER NOT NULL REFERENCES articles(id) ON DELETE CASCADE,
              kind TEXT NOT NULL, model TEXT NOT NULL, result TEXT NOT NULL, created_at REAL NOT NULL,
              PRIMARY KEY(article_id, kind));
            CREATE TABLE IF NOT EXISTS ai_usage(
              month TEXT PRIMARY KEY, requests INTEGER NOT NULL DEFAULT 0,
              input_tokens INTEGER NOT NULL DEFAULT 0, output_tokens INTEGER NOT NULL DEFAULT 0);
            CREATE TABLE IF NOT EXISTS tombstones(
              feed_id INTEGER NOT NULL REFERENCES feeds(id) ON DELETE CASCADE, guid TEXT NOT NULL,
              deleted_at REAL NOT NULL, PRIMARY KEY(feed_id, guid));
            """)
            try db.execute("INSERT INTO collections(name, icon, is_system, sort) VALUES ('Unsorted', 'tray', 1, 0)")
            db.userVersion = 1
        }
        if db.userVersion < 2 {
            // v2: a thumbnail picture per article for the list. Fill it in for articles already stored.
            _ = try? db.execute("ALTER TABLE articles ADD COLUMN image_url TEXT")
            let rows = (try? db.query("SELECT id, url, content, enclosure_url, enclosure_type FROM articles")) ?? []
            try db.transaction {
            for r in rows {
                let item = ParsedItem(guid: "", title: "", url: r.string("url"), content: r.string("content") ?? "",
                                      enclosureURL: r.string("enclosure_url"), enclosureType: r.string("enclosure_type"))
                if let thumb = item.thumbnailURL { _ = try db.execute("UPDATE articles SET image_url = ? WHERE id = ?", thumb, r.int("id")) }
            }
            }
            db.userVersion = 2
        }
        if db.userVersion < 3 {
            // v3: resolve thumbnails more carefully (site and feed URL as fallbacks, srcset, lazy images, https).
            let rows = (try? db.query("""
                SELECT a.id, a.url, a.content, a.enclosure_url, a.enclosure_type, f.site_url, f.url AS feed_url
                FROM articles a JOIN feeds f ON f.id = a.feed_id
                """)) ?? []
            try db.transaction {
                for r in rows {
                    let item = ParsedItem(guid: "", title: "", url: r.string("url"), content: r.string("content") ?? "",
                                          enclosureURL: r.string("enclosure_url"), enclosureType: r.string("enclosure_type"))
                    let thumb = item.thumbnailURL(fallbackBases: [r.string("site_url").flatMap(URL.init(string:)),
                                                                  r.string("feed_url").flatMap(URL.init(string:))])
                    _ = try db.execute("UPDATE articles SET image_url = ? WHERE id = ?", thumb, r.int("id"))
                }
            }
            db.userVersion = 3
        }
        if db.userVersion < 4 {
            // v4: full articles saved by the old extractor often held related posts or nothing useful;
            // drop them so they're fetched again with the new one when opened.
            _ = try? db.execute("UPDATE articles SET full_content = NULL, full_fetched_at = NULL")
            db.userVersion = 4
        }
        if db.userVersion < 5 {
            // v5: list previews skip credits, bylines and metadata lines and start with the real text.
            _ = try? db.transaction {
                for r in (try db.query("SELECT id, content FROM articles")) {
                    _ = try db.execute("UPDATE articles SET preview = ? WHERE id = ?", Normalize.preview(r.string("content") ?? ""), r.int("id"))
                }
            }
            db.userVersion = 5
        }
        if db.userVersion < 6 {
            // v6: the caption of a lead picture found on the article's page.
            _ = try? db.execute("ALTER TABLE articles ADD COLUMN image_caption TEXT")
            db.userVersion = 6
        }
        if db.userVersion < 7 {
            // v7: failed refreshes in a row. Feeds already failing count as broken straight away.
            _ = try? db.execute("ALTER TABLE feeds ADD COLUMN fail_count INTEGER NOT NULL DEFAULT 0")
            _ = try? db.execute("UPDATE feeds SET fail_count = 3 WHERE failing_since IS NOT NULL")
            db.userVersion = 7
        }
        if db.userVersion < 8 {
            // v8: the reader's per-feed "Read as a browser" choice.
            _ = try? db.execute("ALTER TABLE feeds ADD COLUMN read_as_browser INTEGER NOT NULL DEFAULT 0")
            db.userVersion = 8
        }
        if db.userVersion < 9 {
            // v9: when Lento last looked on the article's page for a picture (found or not), so it never asks twice.
            _ = try? db.execute("ALTER TABLE articles ADD COLUMN image_checked_at REAL")
            db.userVersion = 9
        }
        if db.userVersion < 10 {
            // v10: muted words, names and links. Matching articles are kept but hidden.
            try db.execute("""
                CREATE TABLE IF NOT EXISTS mutes(
                  id INTEGER PRIMARY KEY, term TEXT NOT NULL, field TEXT NOT NULL DEFAULT 'any',
                  feed_id INTEGER REFERENCES feeds(id) ON DELETE CASCADE, created_at REAL NOT NULL)
                """)
            _ = try? db.execute("ALTER TABLE articles ADD COLUMN muted INTEGER NOT NULL DEFAULT 0")
            db.userVersion = 10
        }
        if db.userVersion < 11 {
            // v11: per-feed notifications.
            _ = try? db.execute("ALTER TABLE feeds ADD COLUMN notify INTEGER NOT NULL DEFAULT 0")
            db.userVersion = 11
        }
        if db.userVersion < 12 {
            // v12: articles the reader deletes. The tombstone also remembers the article's link and
            // headline, so a feed that changes the entry's id doesn't bring it back, and a copy of
            // the article for 30 days, for Recently Deleted.
            _ = try? db.execute("ALTER TABLE tombstones ADD COLUMN by_reader INTEGER NOT NULL DEFAULT 0")
            _ = try? db.execute("ALTER TABLE tombstones ADD COLUMN link_key TEXT")
            _ = try? db.execute("ALTER TABLE tombstones ADD COLUMN title_key TEXT")
            _ = try? db.execute("ALTER TABLE tombstones ADD COLUMN title TEXT")
            _ = try? db.execute("ALTER TABLE tombstones ADD COLUMN last_seen_at REAL")
            _ = try? db.execute("ALTER TABLE tombstones ADD COLUMN snapshot TEXT")
            try db.execute("CREATE INDEX IF NOT EXISTS tombstones_reader ON tombstones(feed_id, by_reader)")
            db.userVersion = 12
        }
        if db.userVersion < 13 {
            // v13: mutes match like Smart Feed text rules. Existing ones keep matching any part of a word.
            _ = try? db.execute("ALTER TABLE mutes ADD COLUMN mode TEXT NOT NULL DEFAULT 'text'")
            _ = try? db.execute("ALTER TABLE mutes ADD COLUMN match_case INTEGER NOT NULL DEFAULT 0")
            db.userVersion = 13
        }
        if db.userVersion < 14 {
            // v14: "Today so far", the AI brief of each day, kept on this Mac.
            try db.execute("CREATE TABLE IF NOT EXISTS briefs(day TEXT PRIMARY KEY, json TEXT NOT NULL, updated_at REAL NOT NULL)")
            db.userVersion = 14
        }
        if db.userVersion < 15 {
            // v15: Lento's own entries (the day's brief) live in a hidden feed of kind 1.
            _ = try? db.execute("ALTER TABLE feeds ADD COLUMN kind INTEGER NOT NULL DEFAULT 0")
            db.userVersion = 15
        }
        if db.userVersion < 16 {
            // v16: a short digest of each article the brief reads, written once and kept here.
            try db.execute("CREATE TABLE IF NOT EXISTS brief_digests(article_id INTEGER PRIMARY KEY REFERENCES articles(id) ON DELETE CASCADE, text TEXT NOT NULL, model TEXT NOT NULL DEFAULT '', created_at REAL NOT NULL)")
            db.userVersion = 16
        }
        if db.userVersion < 17 {
            // v17: small models sometimes copied the old prompt's example digest (a central bank
            // rate rise) for a real article; those digests are written again.
            try db.execute("DELETE FROM brief_digests WHERE text LIKE '%main rate to 4.5%'")
            db.userVersion = 17
        }
        if db.userVersion < 18 {
            // v18: search covers the author and feed name too (a third column). The index is copied
            // over as it is; articles missing from it are added by `fillSearchIndex()` later.
            try db.execute("""
                CREATE VIRTUAL TABLE IF NOT EXISTS articles_fts_v18 USING fts5(title, body, meta, tokenize = 'unicode61 remove_diacritics 2');
                INSERT INTO articles_fts_v18(rowid, title, body, meta)
                  SELECT x.rowid, x.title, x.body, TRIM(COALESCE(a.author, '') || ' ' || COALESCE(NULLIF(f.title, ''), f.url, ''))
                  FROM articles_fts x JOIN articles a ON a.id = x.rowid JOIN feeds f ON f.id = a.feed_id;
                DROP TABLE articles_fts;
                ALTER TABLE articles_fts_v18 RENAME TO articles_fts;
                CREATE TABLE IF NOT EXISTS search_fill(article_id INTEGER PRIMARY KEY);
                INSERT OR IGNORE INTO search_fill SELECT id FROM articles WHERE full_content IS NOT NULL;
                """)
            db.userVersion = 18
        }
        if db.userVersion < 19 {
            // v19: the index's words, for finding ones close to a mistyped search.
            try db.execute("CREATE VIRTUAL TABLE IF NOT EXISTS articles_fts_terms USING fts5vocab(articles_fts, 'row')")
            db.userVersion = 19
        }
    }

    // MARK: Mutes

    public func mutes() -> [MuteRule] {
        ((try? db.query("SELECT id, term, field, feed_id, mode, match_case FROM mutes ORDER BY feed_id IS NOT NULL, term COLLATE NOCASE")) ?? []).map {
            MuteRule(id: $0.int("id")!, term: $0.string("term") ?? "", field: MuteRule.Field(rawValue: $0.string("field") ?? "") ?? .anywhere,
                     feedID: $0.int("feed_id"), mode: MuteRule.Mode(rawValue: $0.string("mode") ?? "") ?? .text,
                     matchCase: $0.bool("match_case"))
        }
    }

    @discardableResult
    public func addMute(_ m: MuteRule, now: Date = Date()) throws -> Int64 {
        try db.execute("INSERT INTO mutes(term, field, feed_id, created_at, mode, match_case) VALUES (?, ?, ?, ?, ?, ?)",
                       m.cleanTerm, m.field.rawValue, m.feedID, now, m.mode.rawValue, m.matchCase)
        return db.lastInsertID
    }

    /// How many articles a mute would hide (for the editor's live count).
    public func countMatching(_ m: MuteRule) -> Int {
        guard let part = m.sql else { return 0 }
        let feed = m.feedID.map { " AND a.feed_id = \($0)" } ?? ""
        return (try? db.query("SELECT COUNT(*) AS n FROM articles a WHERE \(part.clause)\(feed)", args: part.args).first?.int("n")).flatMap { $0 }.map(Int.init) ?? 0
    }

    public func deleteMute(_ id: Int64) throws { try db.execute("DELETE FROM mutes WHERE id = ?", id) }

    /// Mark which articles the mutes hide: all of them, or one feed's (after a refresh).
    /// Returns how many are hidden in what it looked at.
    @discardableResult
    public func applyMutes(feedID: Int64? = nil) throws -> Int {
        let parts = mutes().filter { feedID == nil || $0.feedID == nil || $0.feedID == feedID }.compactMap(\.sql)
        let scope = feedID.map { " WHERE feed_id = \($0)" } ?? ""
        let scopeAnd = feedID.map { " AND a.feed_id = \($0)" } ?? ""
        return try db.transaction {
            if parts.isEmpty {
                try db.execute("UPDATE articles SET muted = 0\(scope.isEmpty ? " WHERE muted = 1" : scope + " AND muted = 1")")
                return 0
            }
            let cond = parts.map(\.clause).joined(separator: " OR ")
            let args: [Any?] = parts.flatMap(\.args)
            try db.execute("UPDATE articles AS a SET muted = CASE WHEN \(cond) AND a.feed_id NOT IN (SELECT id FROM feeds WHERE kind = 1) THEN 1 ELSE 0 END WHERE 1 = 1\(scopeAnd)", args: args)
            return Int(try db.scalarInt("SELECT COUNT(*) FROM articles WHERE muted = 1\(scope.isEmpty ? "" : " AND feed_id = \(feedID!)")"))
        }
    }

    public func mutedCount() -> Int { Int((try? db.scalarInt("SELECT COUNT(*) FROM articles WHERE muted = 1")) ?? 0) }

    static func day(_ d: Date) -> Int64 { Int64(floor(d.timeIntervalSince1970 / 86_400)) }

    // MARK: Collections

    public func collections() -> [FeedCollection] {
        let rows = (try? db.query("SELECT * FROM collections ORDER BY is_system DESC, sort, name COLLATE NOCASE")) ?? []
        return rows.map { r in
            FeedCollection(id: r.int("id")!, name: r.string("name") ?? "", icon: r.string("icon") ?? "folder",
                       parentID: r.int("parent_id"), sort: Int(r.int("sort") ?? 0),
                       collapsed: r.bool("collapsed"), isSystem: r.bool("is_system"),
                       retentionDays: r.int("retention_days").map { Int($0) })
        }
    }

    @discardableResult
    public func createCollection(name: String, icon: String = "folder", parentID: Int64? = nil) throws -> Int64 {
        let sort = try db.scalarInt("SELECT COALESCE(MAX(sort), 0) + 1 FROM collections")
        try db.execute("INSERT INTO collections(name, icon, parent_id, sort) VALUES (?, ?, ?, ?)", name, icon, parentID, sort)
        return db.lastInsertID
    }

    public func renameCollection(_ id: Int64, to name: String) throws {
        try db.execute("UPDATE collections SET name = ? WHERE id = ?", name, id)
    }

    public func setCollectionIcon(_ id: Int64, _ icon: String) throws {
        try db.execute("UPDATE collections SET icon = ? WHERE id = ?", icon, id)
    }

    public func setCollectionCollapsed(_ id: Int64, _ collapsed: Bool) throws {
        try db.execute("UPDATE collections SET collapsed = ? WHERE id = ?", collapsed, id)
    }

    public func setCollectionRetention(_ id: Int64, days: Int?) throws {
        try db.execute("UPDATE collections SET retention_days = ? WHERE id = ?", days, id)
    }

    /// Move a collection under `parentID` (nil = top level). Refuses cycles and moving Unsorted.
    @discardableResult
    public func moveCollection(_ id: Int64, under parentID: Int64?, before siblingID: Int64? = nil) throws -> Bool {
        guard id != unsortedID, id != parentID else { return false }
        let all = collections()
        if let p = parentID, Self.descendants(of: id, in: all).contains(p) { return false }
        try db.execute("UPDATE collections SET parent_id = ? WHERE id = ?", parentID, id)
        // Re-number siblings so `id` lands before `siblingID` (or last).
        var siblings = collections().filter { $0.parentID == parentID && $0.id != id && !$0.isSystem }.map(\.id)
        if let s = siblingID, let i = siblings.firstIndex(of: s) { siblings.insert(id, at: i) } else { siblings.append(id) }
        for (i, cid) in siblings.enumerated() {
            try db.execute("UPDATE collections SET sort = ? WHERE id = ?", i + 1, cid)
        }
        return true
    }

    /// Delete a collection: its feeds go to Unsorted, its children move up a level.
    public func deleteCollection(_ id: Int64) throws {
        guard id != unsortedID else { return }
        try db.transaction {
            let parent = try db.query("SELECT parent_id FROM collections WHERE id = ?", id).first?.int("parent_id")
            try db.execute("UPDATE collections SET parent_id = ? WHERE parent_id = ?", parent, id)
            try db.execute("UPDATE feeds SET collection_id = ? WHERE collection_id = ?", unsortedID, id)
            try db.execute("DELETE FROM collections WHERE id = ?", id)
        }
    }

    /// `id` and every collection nested under it.
    public static func descendants(of id: Int64, in all: [FeedCollection]) -> Set<Int64> {
        var out: Set<Int64> = [id]
        var frontier = [id]
        while let cur = frontier.popLast() {
            for c in all where c.parentID == cur && !out.contains(c.id) {
                out.insert(c.id); frontier.append(c.id)
            }
        }
        return out
    }

    // MARK: Feeds

    private func feed(from r: SQLRow) -> Feed {
        var f = Feed(id: r.int("id")!, url: r.string("url") ?? "", siteURL: r.string("site_url"),
             title: r.string("title") ?? "", feedDescription: r.string("description"),
             iconURL: r.string("icon_url"), collectionID: r.int("collection_id") ?? unsortedID,
             note: r.string("note"), fullText: r.bool("full_text"),
             subscribedAt: r.date("subscribed_at") ?? Date(), lastFetchedAt: r.date("last_fetched_at"),
             lastPostedAt: r.date("last_posted_at"), lastOpenedAt: r.date("last_opened_at"),
             failingSince: r.date("failing_since"), lastError: r.string("last_error"))
        f.failCount = Int(r.int("fail_count") ?? 0)
        f.readAsBrowser = r.bool("read_as_browser")
        f.notify = r.bool("notify")
        return f
    }

    public func feeds() -> [Feed] {
        ((try? db.query("SELECT * FROM feeds WHERE removed_at IS NULL AND kind = 0 ORDER BY title COLLATE NOCASE")) ?? []).map(feed(from:))
    }

    public func feed(_ id: Int64) -> Feed? {
        (try? db.query("SELECT * FROM feeds WHERE id = ?", id))?.first.map(feed(from:))
    }

    public func feed(url: String) -> Feed? {
        let key = TidyRules.normalize(url)
        return feeds().first { TidyRules.normalize($0.url) == key }
    }

    public func feedConditionalHeaders(_ id: Int64) -> (etag: String?, lastModified: String?) {
        let r = (try? db.query("SELECT etag, last_modified FROM feeds WHERE id = ?", id))?.first
        return (r?.string("etag"), r?.string("last_modified"))
    }

    /// Subscribe. Inserts the feed's current items too.
    @discardableResult
    public func addFeed(url: String, parsed: ParsedFeed?, title: String? = nil, collectionID: Int64? = nil,
                        now: Date = Date()) throws -> Int64 {
        let p = parsed ?? ParsedFeed()
        try db.execute("""
            INSERT INTO feeds(url, site_url, title, description, icon_url, collection_id, subscribed_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """, url, p.siteURL, (title?.isEmpty == false ? title! : p.title), p.description, p.iconURL,
            collectionID ?? unsortedID, now)
        let id = db.lastInsertID
        if !p.items.isEmpty { try upsertItems(feedID: id, items: p.items, now: now) }
        return id
    }

    /// Refresh a feed's details. A title already set (by the feed, a starter pick or the user) is kept.
    public func updateFeedMeta(_ id: Int64, parsed p: ParsedFeed) throws {
        try db.execute("""
            UPDATE feeds SET title = CASE WHEN title = '' AND ? <> '' THEN ? ELSE title END,
              site_url = COALESCE(?, site_url), description = COALESCE(?, description),
              icon_url = COALESCE(icon_url, ?) WHERE id = ?
            """, p.title, p.title, p.siteURL, p.description, p.iconURL, id)
    }

    public func setFeedIcon(_ id: Int64, _ url: String) throws {
        try db.execute("UPDATE feeds SET icon_url = ? WHERE id = ?", url, id)
    }
    public func setFeedTitle(_ id: Int64, _ title: String) throws {
        try db.execute("UPDATE feeds SET title = ? WHERE id = ?", title, id)
    }
    public func setFeedCollection(_ id: Int64, _ collectionID: Int64) throws {
        try db.execute("UPDATE feeds SET collection_id = ? WHERE id = ?", collectionID, id)
    }
    public func setFeedNote(_ id: Int64, _ note: String?) throws {
        try db.execute("UPDATE feeds SET note = ? WHERE id = ?", note?.isEmpty == true ? nil : note, id)
    }
    public func setFeedNotify(_ id: Int64, _ on: Bool) throws {
        try db.execute("UPDATE feeds SET notify = ? WHERE id = ?", on, id)
    }

    public func maxArticleID() -> Int64 { (try? db.scalarInt("SELECT COALESCE(MAX(id), 0) FROM articles")) ?? 0 }

    /// What to tell the reader about after a refresh: unread, unmuted articles newer than `afterID`
    /// from feeds that notify, plus the matches of Smart Feeds that notify. A story several feeds carry
    /// counts once (where it first appears), and an article in a notifying feed isn't repeated for a
    /// Smart Feed. Grouped per feed or Smart Feed, newest first.
    public func notificationBatch(afterID: Int64, smartFeeds smart: [SmartFeed], limit: Int = 300) -> [NotificationGroup] {
        let rows = ((try? db.query("""
            SELECT \(Self.summaryColumns) FROM articles a JOIN feeds f ON f.id = a.feed_id
            WHERE a.id > ? AND a.read = 0 AND a.muted = 0 AND f.removed_at IS NULL AND f.kind = 0
            ORDER BY a.published_at DESC LIMIT ?
            """, afterID, limit)) ?? []).map(summary)
        guard !rows.isEmpty else { return [] }
        let collapsed = StoryGroups.collapse(rows)
        let fresh = collapsed.kept
        let notifying = Set(feeds().filter(\.notify).map(\.id))
        var groups: [NotificationGroup] = []
        var told = Set<Int64>()
        var byFeed: [Int64: [ArticleSummary]] = [:]
        for a in fresh where notifying.contains(a.feedID) { byFeed[a.feedID, default: []].append(a); told.insert(a.id) }
        for (feedID, list) in byFeed.sorted(by: { $0.value[0].date > $1.value[0].date }) {
            groups.append(NotificationGroup(kind: .feed(feedID), name: list[0].feedTitle, articles: list))
        }
        let freshIDs = Set(fresh.map(\.id))
        for f in smart where f.notify {
            let matches = Set(articles(ArticleQuery(source: .smart(f.rule), limit: limit)).map(\.id))
            let list = fresh.filter { freshIDs.contains($0.id) && matches.contains($0.id) && !told.contains($0.id) }
            guard !list.isEmpty else { continue }
            list.forEach { told.insert($0.id) }
            groups.append(NotificationGroup(kind: .smart(f.id), name: f.name, articles: list))
        }
        return groups
    }

    public func setFeedReadAsBrowser(_ id: Int64, _ on: Bool) throws {
        try db.execute("UPDATE feeds SET read_as_browser = ? WHERE id = ?", on, id)
    }

    public func setFeedFullText(_ id: Int64, _ on: Bool) throws {
        try db.execute("UPDATE feeds SET full_text = ? WHERE id = ?", on, id)
    }

    /// Soft-remove (undoable). `purgeRemoved` deletes for real.
    public func removeFeeds(_ ids: [Int64], now: Date = Date()) throws {
        try db.transaction {
            for id in ids { try db.execute("UPDATE feeds SET removed_at = ? WHERE id = ?", now, id) }
        }
    }
    public func restoreFeeds(_ ids: [Int64]) throws {
        try db.transaction {
            for id in ids { try db.execute("UPDATE feeds SET removed_at = NULL WHERE id = ?", id) }
        }
    }
    public func purgeRemoved() throws {
        try db.execute("DELETE FROM feeds WHERE removed_at IS NOT NULL")
    }

    // MARK: Today brief

    public func brief(day: String) -> DailyBrief.Brief? {
        guard let j = try? db.query("SELECT json FROM briefs WHERE day = ?", day).first?.string("json") else { return nil }
        return try? JSONDecoder().decode(DailyBrief.Brief.self, from: Data(j.utf8))
    }

    /// The last brief before `day` ("Yesterday's brief").
    public func briefBefore(day: String) -> DailyBrief.Brief? {
        guard let j = try? db.query("SELECT json FROM briefs WHERE day < ? ORDER BY day DESC LIMIT 1", day).first?.string("json") else { return nil }
        return try? JSONDecoder().decode(DailyBrief.Brief.self, from: Data(j.utf8))
    }

    /// The hidden feed that holds the day's briefs as articles. Made the first time it's needed.
    public func briefFeedID(now: Date = Date()) throws -> Int64 {
        if let id = try db.query("SELECT id FROM feeds WHERE kind = 1 LIMIT 1").first?.int("id") { return id }
        let unsorted = try db.query("SELECT id FROM collections WHERE is_system = 1 ORDER BY id LIMIT 1").first?.int("id") ?? 1
        try db.execute("INSERT INTO feeds(url, title, collection_id, subscribed_at, kind) VALUES ('lento:brief', 'Lento', ?, ?, 1)", unsorted, now)
        return db.lastInsertID
    }

    public func briefArticleID(day: String) -> Int64? {
        guard let f = try? briefFeedID() else { return nil }
        return try? db.query("SELECT id FROM articles WHERE feed_id = ? AND guid = ?", f, DailyBrief.guid(day: day)).first?.int("id")
    }

    /// Write the day's brief entry: made the first time (dated then), its text replaced after.
    /// `unread` marks it unread again (there's something new in it).
    @discardableResult
    public func writeBriefArticle(day: String, title: String, html: String, plain: String, preview: String,
                                  at: Date, unread: Bool) throws -> Int64 {
        let f = try briefFeedID(now: at)
        let guid = DailyBrief.guid(day: day)
        return try db.transaction {
            if let id = try db.query("SELECT id FROM articles WHERE feed_id = ? AND guid = ?", f, guid).first?.int("id") {
                try db.execute("UPDATE articles SET title = ?, content = ?, preview = ?, word_count = ?, received_at = ?, published_at = ?\(unread ? ", read = 0" : "") WHERE id = ?",
                               title, html, preview, plain.split(whereSeparator: \.isWhitespace).count, at, at, id)
                try db.execute("DELETE FROM articles_fts WHERE rowid = ?", id)
                try db.execute(Self.ftsInsert, id, title, plain, id)
                return id
            }
            try db.execute("""
                INSERT INTO articles(feed_id, guid, url, title, author, preview, content, published_at, received_at, word_count, read)
                VALUES (?, ?, NULL, ?, NULL, ?, ?, ?, ?, ?, ?)
                """, f, guid, title, preview, html, at, at, plain.split(whereSeparator: \.isWhitespace).count, unread ? 0 : 1)
            let id = db.lastInsertID
            try db.execute(Self.ftsInsert, id, title, plain, id)
            return id
        }
    }

    /// Past days' entries keep "Today so far" until renamed for their day.
    public func retitleBriefs(now: Date = Date()) throws {
        guard let f = try? briefFeedID() else { return }
        let today = DailyBrief.guid(day: DailyBrief.day(now))
        for r in try db.query("SELECT id, guid, title FROM articles WHERE feed_id = ? AND guid != ?", f, today) {
            guard let id = r.int("id"), let g = r.string("guid"), g.hasPrefix("brief-") else { continue }
            let want = DailyBrief.title(day: String(g.dropFirst(6)), now: now)
            if r.string("title") != want {
                try db.execute("UPDATE articles SET title = ? WHERE id = ?", want, id)
                try db.execute("UPDATE articles_fts SET title = ? WHERE rowid = ?", want, id)
            }
        }
    }

    /// Delete a day's brief (its entry and what it knows). Nothing to keep from coming back: it's ours.
    public func deleteBrief(day: String) throws {
        let f = try briefFeedID()
        try db.execute("DELETE FROM articles WHERE feed_id = ? AND guid = ?", f, DailyBrief.guid(day: day))
        try db.execute("DELETE FROM briefs WHERE day = ?", day)
    }

    public func isBrief(articleID: Int64) -> Bool {
        (try? db.query("SELECT 1 FROM articles a JOIN feeds f ON f.id = a.feed_id WHERE a.id = ? AND f.kind = 1", articleID).first) != nil
    }

    /// Titles and feeds of the brief's sources, for its links.
    public func briefLinkSources(_ ids: [Int64]) -> [Int64: (title: String, feed: String)] {
        guard !ids.isEmpty else { return [:] }
        let list = Set(ids).map(String.init).joined(separator: ",")
        var out: [Int64: (title: String, feed: String)] = [:]
        for r in (try? db.query("SELECT a.id, a.title, COALESCE(NULLIF(f.title, ''), f.url) AS feed FROM articles a JOIN feeds f ON f.id = a.feed_id WHERE a.id IN (\(list))")) ?? [] {
            if let id = r.int("id") { out[id] = (r.string("title") ?? "", r.string("feed") ?? "") }
        }
        return out
    }

    /// The brief's articles with their dates, for the list at its end (articles that are gone are left out).
    public func briefSourceDetails(_ ids: [Int64]) -> [DailyBrief.SourceDetail] {
        guard !ids.isEmpty else { return [] }
        let list = Set(ids).map(String.init).joined(separator: ",")
        let sql = "SELECT a.id, a.title, a.published_at, a.received_at, COALESCE(NULLIF(f.title, ''), f.url) AS feed FROM articles a JOIN feeds f ON f.id = a.feed_id WHERE a.id IN (\(list))"
        return ((try? db.query(sql)) ?? []).compactMap { r in
            guard let id = r.int("id"), let p = r.date("published_at"), let rc = r.date("received_at") else { return nil }
            return DailyBrief.SourceDetail(id: id, title: r.string("title") ?? "", feed: r.string("feed") ?? "", published: p, received: rc)
        }
    }

    /// Feed names for the brief's source chips (articles that are gone are left out).
    public func briefSources(_ ids: [Int64]) -> [Int64: String] {
        guard !ids.isEmpty else { return [:] }
        let list = Set(ids).map(String.init).joined(separator: ",")
        var out: [Int64: String] = [:]
        for r in (try? db.query("SELECT a.id, COALESCE(NULLIF(f.title, ''), f.url) AS feed FROM articles a JOIN feeds f ON f.id = a.feed_id WHERE a.id IN (\(list))")) ?? [] {
            if let id = r.int("id") { out[id] = r.string("feed") ?? "" }
        }
        return out
    }

    /// The digests already written for these articles.
    public func briefDigests(_ ids: [Int64]) -> [Int64: String] {
        guard !ids.isEmpty else { return [:] }
        let list = Set(ids).map(String.init).joined(separator: ",")
        var out: [Int64: String] = [:]
        for r in (try? db.query("SELECT article_id, text FROM brief_digests WHERE article_id IN (\(list))")) ?? [] {
            if let id = r.int("article_id"), let t = r.string("text"), !t.isEmpty { out[id] = t }
        }
        return out
    }

    public func saveBriefDigests(_ digests: [Int64: String], model: String, at: Date = Date()) throws {
        for (id, text) in digests {
            try db.execute("INSERT OR REPLACE INTO brief_digests(article_id, text, model, created_at) VALUES (?, ?, ?, ?)", id, text, model, at)
        }
        // A month of digests is plenty, like the briefs.
        try db.execute("DELETE FROM brief_digests WHERE created_at < ?", at.addingTimeInterval(-31 * 86_400))
    }

    public func saveBrief(_ b: DailyBrief.Brief) throws {
        let j = String(decoding: try JSONEncoder().encode(b), as: UTF8.self)
        try db.execute("INSERT OR REPLACE INTO briefs(day, json, updated_at) VALUES (?, ?, ?)", b.day, j, b.updatedAt)
        // A month of briefs is plenty.
        try db.execute("DELETE FROM briefs WHERE day NOT IN (SELECT day FROM briefs ORDER BY day DESC LIMIT 31)")
        // Their entries go after a month too, unless starred.
        if let f = try? briefFeedID() {
            try db.execute("DELETE FROM articles WHERE feed_id = ? AND starred = 0 AND published_at < ?", f, b.updatedAt.addingTimeInterval(-31 * 86_400))
        }
    }

    /// Articles received since `start`, not muted, from feeds still subscribed; only these
    /// collections when given.
    /// Today's articles for the brief: published since `start` (the Today list's rule), newest first.
    public func briefCandidates(since start: Date, collections: [Int64] = [], skipRead: Bool = false) -> [DailyBrief.Item] {
        var sql = """
            SELECT a.id, a.title, a.preview, a.received_at, a.published_at, COALESCE(NULLIF(f.title, ''), f.url) AS feed
            FROM articles a JOIN feeds f ON f.id = a.feed_id
            WHERE a.published_at >= ? AND a.muted = 0 AND f.removed_at IS NULL AND f.kind = 0
            """
        if !collections.isEmpty { sql += " AND f.collection_id IN (\(collections.map(String.init).joined(separator: ",")))" }
        if skipRead { sql += " AND a.read = 0" }
        sql += " ORDER BY a.published_at DESC LIMIT 400"
        return ((try? db.query(sql, start)) ?? []).compactMap { r in
            guard let id = r.int("id") else { return nil }
            return DailyBrief.Item(id: id, title: r.string("title") ?? "", feed: r.string("feed") ?? "",
                                   preview: r.string("preview") ?? "", received: r.date("received_at") ?? start,
                                   published: r.date("published_at"))
        }
    }

    // MARK: Deleting articles

    /// The headline's words and the day it was published: how a deleted article is recognized
    /// when its feed gives it a new id and a new link.
    public static func titleKey(_ title: String, _ published: Date?) -> String {
        let words = StoryGroups.titleWords(title)
        guard words.count >= 3, let published else { return "" }
        return words.joined(separator: " ") + "|" + String(Int(published.timeIntervalSince1970 / 86_400))
    }

    /// Delete articles for good: they leave every list and never come back on refresh. A copy is
    /// kept for 30 days so they can be restored (Recently Deleted).
    public func deleteArticles(_ ids: [Int64], now: Date = Date()) throws {
        guard !ids.isEmpty else { return }
        let list = ids.map(String.init).joined(separator: ",")
        let rows = try db.query("SELECT id, feed_id, guid, url, title, published_at FROM articles WHERE id IN (\(list))")
        try db.transaction {
            for r in rows {
                guard let id = r.int("id"), let feed = r.int("feed_id"), let guid = r.string("guid") else { continue }
                let title = r.string("title") ?? ""
                try db.execute("""
                    INSERT OR REPLACE INTO tombstones(feed_id, guid, deleted_at, by_reader, link_key, title_key, title, last_seen_at, snapshot)
                    SELECT feed_id, guid, ?, 1, ?, ?, title, ?, json_object(
                      'url', url, 'title', title, 'author', author, 'preview', preview, 'content', content,
                      'full_content', full_content, 'published_at', published_at, 'received_at', received_at,
                      'read', read, 'starred', starred, 'enclosure_url', enclosure_url, 'enclosure_type', enclosure_type,
                      'word_count', word_count, 'image_url', image_url, 'image_caption', image_caption)
                    FROM articles WHERE id = ?
                    """, now, StoryGroups.linkKey(r.string("url")), Self.titleKey(title, r.date("published_at")), now, id)
                _ = feed
            }
            try db.execute("DELETE FROM articles WHERE id IN (\(list))")
        }
    }

    public struct DeletedArticle: Identifiable, Hashable, Sendable {
        public var feedID: Int64
        public var guid: String
        public var title: String
        public var feedTitle: String
        public var deletedAt: Date
        public var id: String { "\(feedID)|\(guid)" }
    }

    /// Articles the reader deleted in the last 30 days, newest first.
    public func recentlyDeleted(now: Date = Date()) -> [DeletedArticle] {
        let rows = (try? db.query("""
            SELECT t.feed_id, t.guid, t.title, t.deleted_at, f.title AS feed_title FROM tombstones t JOIN feeds f ON f.id = t.feed_id
            WHERE t.by_reader = 1 AND t.snapshot IS NOT NULL AND t.deleted_at >= ? AND f.removed_at IS NULL
            ORDER BY t.deleted_at DESC LIMIT 500
            """, now.addingTimeInterval(-30 * 86_400))) ?? []
        return rows.compactMap { r in
            guard let f = r.int("feed_id"), let g = r.string("guid") else { return nil }
            return DeletedArticle(feedID: f, guid: g, title: r.string("title") ?? "", feedTitle: r.string("feed_title") ?? "",
                                  deletedAt: r.date("deleted_at") ?? now)
        }
    }

    /// Put deleted articles back, as they were. Returns their new ids.
    @discardableResult
    public func restoreDeleted(_ items: [(feedID: Int64, guid: String)]) throws -> [Int64] {
        var out: [Int64] = []
        try db.transaction {
            for (feed, guid) in items {
                guard let r = try db.query("SELECT snapshot FROM tombstones WHERE feed_id = ? AND guid = ? AND by_reader = 1", feed, guid).first,
                      let snap = r.string("snapshot") else { continue }
                let c = try db.execute("""
                    INSERT OR IGNORE INTO articles(feed_id, guid, url, title, author, preview, content, full_content, published_at, received_at,
                      read, starred, enclosure_url, enclosure_type, word_count, image_url, image_caption)
                    SELECT ?, ?, json_extract(s, '$.url'), COALESCE(json_extract(s, '$.title'), ''), json_extract(s, '$.author'),
                      COALESCE(json_extract(s, '$.preview'), ''), COALESCE(json_extract(s, '$.content'), ''), json_extract(s, '$.full_content'),
                      json_extract(s, '$.published_at'), json_extract(s, '$.received_at'), COALESCE(json_extract(s, '$.read'), 0),
                      COALESCE(json_extract(s, '$.starred'), 0), json_extract(s, '$.enclosure_url'), json_extract(s, '$.enclosure_type'),
                      COALESCE(json_extract(s, '$.word_count'), 0), json_extract(s, '$.image_url'), json_extract(s, '$.image_caption')
                    FROM (SELECT ? AS s)
                    """, feed, guid, snap)
                if c > 0 {
                    let id = db.lastInsertID
                    let a = try db.query("SELECT title, content, full_content FROM articles WHERE id = ?", id).first
                    let body = HTML.plainText(a?.string("full_content") ?? a?.string("content") ?? "")
                    try db.execute(Self.ftsInsert, id, a?.string("title") ?? "", body, id)
                    out.append(id)
                }
                try db.execute("DELETE FROM tombstones WHERE feed_id = ? AND guid = ?", feed, guid)
            }
        }
        return out
    }

    /// Reader tombstones: drop the copy after 30 days, and the tombstone once its feed hasn't listed
    /// the article for 90 days.
    public func pruneDeleted(now: Date = Date()) throws {
        try db.execute("UPDATE tombstones SET snapshot = NULL WHERE by_reader = 1 AND snapshot IS NOT NULL AND deleted_at < ?",
                       now.addingTimeInterval(-30 * 86_400))
        try db.execute("DELETE FROM tombstones WHERE by_reader = 1 AND COALESCE(last_seen_at, deleted_at) < ?",
                       now.addingTimeInterval(-90 * 86_400))
    }

    /// Insert new items, skipping known and deleted ones. Returns how many were new.
    @discardableResult
    public func upsertItems(feedID: Int64, items: [ParsedItem], now: Date = Date()) throws -> Int {
        let feedRow = try? db.query("SELECT site_url, url FROM feeds WHERE id = ?", feedID).first
        let bases: [URL?] = [feedRow?.string("site_url").flatMap(URL.init(string:)), feedRow?.string("url").flatMap(URL.init(string:))]
        // Work out what's new before taking the writer: known and deleted items cost one query, and
        // the HTML work (text, preview, picture) is done only for new items, outside the write.
        var known: [String: Bool] = [:]   // guid -> has a picture
        for r in (try? db.query("SELECT guid, image_url FROM articles WHERE feed_id = ?", feedID)) ?? [] {
            if let g = r.string("guid") { known[g] = !(r.string("image_url") ?? "").isEmpty }
        }
        let gone = Set(((try? db.query("SELECT guid FROM tombstones WHERE feed_id = ?", feedID)) ?? []).compactMap { $0.string("guid") })
        // Deleted by the reader: also matched by link (without tracking bits) and by headline and day,
        // for feeds that change an entry's id.
        var goneLinks: [String: String] = [:], goneTitles: [String: String] = [:]   // key -> tombstone guid
        for r in (try? db.query("SELECT guid, link_key, title_key FROM tombstones WHERE feed_id = ? AND by_reader = 1", feedID)) ?? [] {
            guard let g = r.string("guid") else { continue }
            if let l = r.string("link_key"), !l.isEmpty { goneLinks[l] = g }
            if let t = r.string("title_key"), !t.isEmpty { goneTitles[t] = g }
        }
        var stillListed = Set<String>()   // reader tombstones the feed still carries
        struct New { let it: ParsedItem; let date: Date; let plain: String; let preview: String; let words: Int; let thumb: String? }
        var fresh: [New] = [], pictures: [(guid: String, url: String)] = []
        var newest: Date?
        var seen = Set<String>()
        var listedKnown: [String: ParsedItem] = [:]   // items Lento already has, for edits to their text
        for it in items where !it.guid.isEmpty && seen.insert(it.guid).inserted {
            if gone.contains(it.guid) { stillListed.insert(it.guid); continue }
            if !goneLinks.isEmpty || !goneTitles.isEmpty {
                if let l = StoryGroups.linkKey(it.url), let g = goneLinks[l] { stillListed.insert(g); continue }
                if let g = goneTitles[Self.titleKey(it.title, it.published)] { stillListed.insert(g); continue }
            }
            let date = min(it.published ?? now, now)
            newest = max(newest ?? date, date)
            if let hasPicture = known[it.guid] {
                // A feed that starts sending pictures: articles Lento already has get theirs.
                if !hasPicture, let thumb = it.thumbnailURL(fallbackBases: bases) { pictures.append((it.guid, thumb)) }
                if !it.content.isEmpty { listedKnown[it.guid] = it }
                continue
            }
            let plain = HTML.plainText(it.content)
            fresh.append(New(it: it, date: date, plain: plain, preview: Normalize.preview(it.content),
                             words: plain.split(whereSeparator: { $0.isWhitespace }).count, thumb: it.thumbnailURL(fallbackBases: bases)))
        }
        let edited = editedItems(feedID: feedID, listedKnown)
        return try db.transaction {
            var added = 0
            for e in edited {
                try db.execute("UPDATE articles SET content = ?, preview = ?, word_count = ?, enclosure_url = ?, enclosure_type = ? WHERE id = ?",
                               e.it.content, e.preview, e.words, e.it.enclosureURL, e.it.enclosureType, e.id)
                try db.execute("DELETE FROM articles_fts WHERE rowid = ?", e.id)
                try db.execute(Self.ftsInsert, e.id, e.title, e.plain, e.id)
            }
            for g in stillListed {
                try db.execute("UPDATE tombstones SET last_seen_at = ? WHERE feed_id = ? AND guid = ? AND by_reader = 1", now, feedID, g)
            }
            for n in fresh {
                let it = n.it
                let c = try db.execute("""
                    INSERT OR IGNORE INTO articles(feed_id, guid, url, title, author, preview, content, published_at, received_at,
                      enclosure_url, enclosure_type, word_count, image_url)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, feedID, it.guid, it.url, it.title, it.author, n.preview, it.content, n.date, now,
                    it.enclosureURL, it.enclosureType, n.words, n.thumb)
                if c > 0 {
                    let id = db.lastInsertID
                    try db.execute(Self.ftsInsert, id, it.title, n.plain, id)
                }
                added += c
            }
            for p in pictures {
                try db.execute("UPDATE articles SET image_url = ? WHERE feed_id = ? AND guid = ? AND (image_url IS NULL OR image_url = '')",
                               p.url, feedID, p.guid)
            }
            if added > 0 {
                try db.execute("""
                    INSERT INTO feed_stats(feed_id, day, received) VALUES (?, ?, ?)
                    ON CONFLICT(feed_id, day) DO UPDATE SET received = received + excluded.received
                    """, feedID, Self.day(now), added)
            }
            if let newest {
                try db.execute("UPDATE feeds SET last_posted_at = MAX(COALESCE(last_posted_at, 0), ?) WHERE id = ?", newest, feedID)
            }
            if added > 0 { try applyMutes(feedID: feedID) }
            return added
        }
    }

    /// Articles whose text the feed has changed since Lento saved them: a writer's edit, or a feed
    /// that now sends the picture, caption or whole text it used to leave out. Read state, stars
    /// and the page text Lento fetched stay as they are.
    private func editedItems(feedID: Int64, _ listed: [String: ParsedItem])
        -> [(id: Int64, it: ParsedItem, title: String, plain: String, preview: String, words: Int)] {
        guard !listed.isEmpty else { return [] }
        var out: [(id: Int64, it: ParsedItem, title: String, plain: String, preview: String, words: Int)] = []
        let guids = Array(listed.keys)
        for start in stride(from: 0, to: guids.count, by: 400) {
            let chunk = Array(guids[start..<min(start + 400, guids.count)])
            let marks = Array(repeating: "?", count: chunk.count).joined(separator: ",")
            let rows = (try? db.query("SELECT id, guid, title, content FROM articles WHERE feed_id = ? AND guid IN (\(marks))",
                                      args: [feedID] + chunk.map { $0 as Any? })) ?? []
            for r in rows {
                guard let id = r.int("id"), let g = r.string("guid"), let it = listed[g], let saved = r.string("content"),
                      saved != it.content else { continue }
                let plain = HTML.plainText(it.content)
                // A feed that cuts an item down to a teaser or a "members only" line keeps the text Lento has.
                if plain.count * 2 < HTML.plainText(saved).count { continue }
                out.append((id, it, r.string("title") ?? it.title, plain, Normalize.preview(it.content),
                            plain.split(whereSeparator: { $0.isWhitespace }).count))
            }
        }
        return out
    }

    public func recordFetchSuccess(_ id: Int64, etag: String?, lastModified: String?, now: Date = Date()) throws {
        try db.execute("""
            UPDATE feeds SET last_fetched_at = ?, failing_since = NULL, last_error = NULL, fail_count = 0,
              etag = COALESCE(?, etag), last_modified = COALESCE(?, last_modified) WHERE id = ?
            """, now, etag, lastModified, id)
    }

    /// Keep a feed's new address (its https one), unless another subscription already has it.
    public func setFeedURL(_ id: Int64, _ url: String) throws {
        try db.execute("UPDATE feeds SET url = ? WHERE id = ? AND NOT EXISTS (SELECT 1 FROM feeds WHERE url = ?)", url, id, url)
    }

    /// Point a subscription at a new feed address, keeping its articles, read state, tags and
    /// collection. Clears the cached ETag and the failure, so the next refresh starts fresh.
    /// Returns false if another subscription already uses that address.
    @discardableResult
    public func changeFeedURL(_ id: Int64, to url: String) throws -> Bool {
        try db.execute("""
            UPDATE feeds SET url = ?, etag = NULL, last_modified = NULL, failing_since = NULL, last_error = NULL, fail_count = 0
            WHERE id = ? AND NOT EXISTS (SELECT 1 FROM feeds WHERE url = ? AND id != ?)
            """, url, id, url, id) > 0
    }

    public func recordFetchFailure(_ id: Int64, error: String, now: Date = Date()) throws {
        try db.execute("""
            UPDATE feeds SET last_fetched_at = ?, failing_since = COALESCE(failing_since, ?), last_error = ?,
              fail_count = fail_count + 1 WHERE id = ?
            """, now, now, error, id)
    }

    // MARK: Articles

    private static let summaryColumns = """
        a.id, a.feed_id, f.title AS feed_title, f.url AS feed_url, a.title, a.preview, a.url,
        a.published_at, a.read, a.starred, a.image_url
        """

    private func summary(_ r: SQLRow) -> ArticleSummary {
        let ft = r.string("feed_title") ?? ""
        return ArticleSummary(id: r.int("id")!, feedID: r.int("feed_id")!,
                              feedTitle: ft.isEmpty ? (URL(string: r.string("feed_url") ?? "")?.host ?? "") : ft,
                              title: r.string("title") ?? "", preview: r.string("preview") ?? "",
                              url: r.string("url"), date: r.date("published_at") ?? Date(),
                              read: r.bool("read"), starred: r.bool("starred"), imageURL: r.string("image_url"))
    }

    public func articles(_ q: ArticleQuery, now: Date = Date(), calendar: Calendar = .current) -> [ArticleSummary] {
        var (whereSQL, args) = filter(q.source, now: now)
        if !q.includeMuted { whereSQL.append("a.muted = 0") }
        if let r = q.range {
            whereSQL.append("a.published_at >= ? AND a.published_at < ?"); args.append(r.lowerBound); args.append(r.upperBound)
        } else if let start = q.window.start(now: now, calendar: calendar) {
            whereSQL.append("a.published_at >= ?"); args.append(start)
        }
        if let match = Self.ftsQuery(q.search) {
            whereSQL.append("a.id IN (SELECT rowid FROM articles_fts WHERE articles_fts MATCH ?)"); args.append(match)
        }
        if q.unreadOnly { whereSQL.append("a.read = 0") }
        args.append(q.limit)
        let sql = """
            SELECT \(Self.summaryColumns) FROM articles a JOIN feeds f ON f.id = a.feed_id
            WHERE \(whereSQL.joined(separator: " AND ")) ORDER BY a.published_at \(q.oldestFirst ? "ASC" : "DESC") LIMIT ?
            """
        return ((try? db.query(sql, args: args)) ?? []).map(summary)
    }

    /// How many articles a source holds (muted ones left out), for the Smart Feed sheet's preview.
    public func count(_ source: ArticleSource, now: Date = Date()) -> Int {
        var (whereSQL, args) = filter(source, now: now)
        whereSQL.append("a.muted = 0")
        let sql = "SELECT COUNT(*) AS n FROM articles a JOIN feeds f ON f.id = a.feed_id WHERE \(whereSQL.joined(separator: " AND "))"
        return Int((try? db.query(sql, args: args).first?.int("n")) ?? 0)
    }

    /// Articles per local day between `from` and `to`, for the calendar. One indexed query; the
    /// grouping happens here so days follow the reader's own time zone (and daylight saving).
    public func dayCounts(_ source: ArticleSource, from: Date, to: Date, unreadOnly: Bool = false,
                          now: Date = Date(), calendar: Calendar = .current) -> [Date: Int] {
        var (whereSQL, args) = filter(source, now: now)
        whereSQL.append("a.muted = 0")
        whereSQL.append("a.published_at >= ? AND a.published_at < ?"); args.append(from); args.append(to)
        if unreadOnly { whereSQL.append("a.read = 0") }
        let sql = "SELECT a.published_at FROM articles a JOIN feeds f ON f.id = a.feed_id WHERE \(whereSQL.joined(separator: " AND "))"
        var out: [Date: Int] = [:]
        for r in (try? db.query(sql, args: args)) ?? [] {
            if let d = r.date("published_at") { out[calendar.startOfDay(for: d), default: 0] += 1 }
        }
        return out
    }

    /// The WHERE clauses for an article source.
    func filter(_ source: ArticleSource, now: Date) -> ([String], [Any?]) {
        var whereSQL = ["f.removed_at IS NULL"]
        var args: [Any?] = []
        switch source {
        case .all: break
        case .starred: whereSQL.append("a.starred = 1")
        case .feed(let id): whereSQL.append("a.feed_id = ?"); args.append(id)
        case .collection(let id):
            let ids = Self.descendants(of: id, in: collections())
            whereSQL.append("f.collection_id IN (\(ids.map(String.init).joined(separator: ",")))")
            whereSQL.append("f.kind = 0")
        case .smart(let rule):
            let all = Dictionary(smartFeeds().map { ($0.id, $0.rule) }, uniquingKeysWith: { a, _ in a })
            let c = SmartRuleCompiler.compile(rule, collections: collections(), smartFeeds: all, now: now)
            whereSQL.append(c.sql); args.append(contentsOf: c.args.map { $0 as Any? })
            whereSQL.append("f.kind = 0")
        case .tags(let tagIDs, let matchAll):
            if !tagIDs.isEmpty {
                let clause = "(EXISTS (SELECT 1 FROM article_tags t WHERE t.article_id = a.id AND t.tag_id = ?) OR EXISTS (SELECT 1 FROM feed_tags t WHERE t.feed_id = a.feed_id AND t.tag_id = ?))"
                whereSQL.append("(" + tagIDs.map { _ in clause }.joined(separator: matchAll ? " AND " : " OR ") + ")")
                for t in tagIDs { args.append(t); args.append(t) }
            }
        }
        return (whereSQL, args)
    }

    /// Turn free text into a safe FTS5 query: every word must match, as a prefix.
    /// An article in the search index: its title, its text, and its author and feed name.
    static let ftsInsert = """
        INSERT INTO articles_fts(rowid, title, body, meta)
        SELECT ?, ?, ?, TRIM(COALESCE(a.author, '') || ' ' || COALESCE(NULLIF(f.title, ''), f.url, ''))
        FROM articles a JOIN feeds f ON f.id = a.feed_id WHERE a.id = ?
        """

    /// The search as FTS5 understands it: each word matches words starting with it ("lan" finds
    /// "language"), and words "in quotes" match as a phrase.
    public static func ftsQuery(_ raw: String) -> String? {
        func words(_ s: Substring) -> [Substring] { s.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) }
        var parts: [String] = []
        for (i, piece) in raw.split(separator: "\"", omittingEmptySubsequences: false).enumerated() {
            let w = words(piece)
            guard !w.isEmpty else { continue }
            if i % 2 == 1 { parts.append("\"" + w.joined(separator: " ") + "\"") }   // inside quotes
            else { parts += w.map { "\"\($0)\"*" } }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    public func article(_ id: Int64) -> Article? {
        guard let r = (try? db.query("""
            SELECT a.*, f.title AS feed_title FROM articles a JOIN feeds f ON f.id = a.feed_id WHERE a.id = ?
            """, id))?.first else { return nil }
        return Article(id: id, feedID: r.int("feed_id")!, feedTitle: r.string("feed_title") ?? "",
                       title: r.string("title") ?? "", author: r.string("author"), url: r.string("url"),
                       content: r.string("content") ?? "", fullContent: r.string("full_content"),
                       date: r.date("published_at") ?? Date(), read: r.bool("read"), starred: r.bool("starred"),
                       enclosureURL: r.string("enclosure_url"), enclosureType: r.string("enclosure_type"),
                       imageURL: r.string("image_url"), imageCaption: r.string("image_caption"))
    }

    /// How many of a feed's other articles already use this picture (a site-wide share image).
    public func imageUseCount(feedID: Int64, url: String, except id: Int64) -> Int {
        (try? db.scalarInt("SELECT COUNT(*) FROM articles WHERE feed_id = ? AND image_url = ? AND id != ?", feedID, url, id)).map(Int.init) ?? 0
    }

    public func setLeadFigure(_ id: Int64, url: String, caption: String?) throws {
        try db.execute("UPDATE articles SET image_url = ?, image_caption = ? WHERE id = ? AND (image_url IS NULL OR image_url = '' OR image_url = ?)", url, caption, id, url)
    }

    /// Of these articles, the ones with no picture yet whose page hasn't been looked at: id and address.
    public func articlesWantingPicture(_ ids: [Int64]) -> [(id: Int64, url: String)] {
        guard !ids.isEmpty else { return [] }
        let list = ids.map(String.init).joined(separator: ",")
        let rows = (try? db.query("""
            SELECT id, url FROM articles WHERE id IN (\(list)) AND (image_url IS NULL OR image_url = '')
              AND image_checked_at IS NULL AND url IS NOT NULL AND url != ''
            """)) ?? []
        return rows.compactMap { r in r.int("id").flatMap { id in r.string("url").map { (id, $0) } } }
    }

    public func markPictureChecked(_ id: Int64, now: Date = Date()) throws {
        try db.execute("UPDATE articles SET image_checked_at = ? WHERE id = ?", now, id)
    }

    /// A lead picture found later (the page's og:image when the full article was loaded).
    public func setImageURLIfMissing(_ id: Int64, _ url: String) throws {
        try db.execute("UPDATE articles SET image_url = ? WHERE id = ? AND (image_url IS NULL OR image_url = '')", url, id)
    }

    /// The reader opened an article: mark read and count it once for the feed's stats.
    public func markOpened(_ id: Int64, now: Date = Date()) throws {
        try db.transaction {
            guard let r = try db.query("SELECT feed_id, opened_at FROM articles WHERE id = ?", id).first,
                  let feedID = r.int("feed_id") else { return }
            try db.execute("UPDATE articles SET read = 1, read_at = COALESCE(read_at, ?), opened_at = COALESCE(opened_at, ?) WHERE id = ?", now, now, id)
            try db.execute("UPDATE feeds SET last_opened_at = ? WHERE id = ?", now, feedID)
            if r.date("opened_at") == nil {
                try db.execute("""
                    INSERT INTO feed_stats(feed_id, day, opened) VALUES (?, ?, 1)
                    ON CONFLICT(feed_id, day) DO UPDATE SET opened = opened + 1
                    """, feedID, Self.day(now))
            }
        }
    }

    public func setRead(_ id: Int64, _ read: Bool, now: Date = Date()) throws {
        try db.execute("UPDATE articles SET read = ?, read_at = CASE WHEN ? THEN COALESCE(read_at, ?) ELSE NULL END WHERE id = ?",
                       read, read, now, id)
    }

    public func setStarred(_ id: Int64, _ starred: Bool) throws {
        try db.execute("UPDATE articles SET starred = ? WHERE id = ?", starred, id)
    }

    public func markAllRead(feedID: Int64, now: Date = Date()) throws {
        try db.execute("UPDATE articles SET read = 1, read_at = COALESCE(read_at, ?) WHERE feed_id = ? AND read = 0", now, feedID)
    }

    public func markRead(_ ids: [Int64], now: Date = Date()) throws {
        try db.transaction {
            for id in ids { try db.execute("UPDATE articles SET read = 1, read_at = COALESCE(read_at, ?) WHERE id = ?", now, id) }
        }
    }

    public func setFullContent(_ id: Int64, _ html: String, now: Date = Date()) throws {
        try db.execute("UPDATE articles SET full_content = ?, full_fetched_at = ? WHERE id = ?", html, now, id)
        // Search finds what the whole page says, not only the feed's excerpt.
        let plain = HTML.plainText(html)
        if !plain.isEmpty { try db.execute("UPDATE articles_fts SET body = ? WHERE rowid = ?", plain, id) }
    }

    /// Put what's missing into the search index, a batch at a time: articles that aren't in it,
    /// and pages downloaded before search read them. Returns what it did, nothing when done.
    @discardableResult
    public func fillSearchIndex(batch: Int = 200) -> (missing: Int, pages: Int) {
        var missing = 0, pages = 0
        let gone = (try? db.query("""
            SELECT a.id, a.title, a.content, a.full_content FROM articles a
            WHERE NOT EXISTS (SELECT 1 FROM articles_fts x WHERE x.rowid = a.id) LIMIT ?
            """, batch)) ?? []
        let fill = (try? db.query("""
            SELECT a.id, a.full_content FROM search_fill s JOIN articles a ON a.id = s.article_id LIMIT ?
            """, batch)) ?? []
        let orphans = (try? db.query("SELECT article_id FROM search_fill s WHERE NOT EXISTS (SELECT 1 FROM articles a WHERE a.id = s.article_id) LIMIT ?", batch)) ?? []
        // The text work is done before taking the writer.
        let add = gone.compactMap { r -> (Int64, String, String)? in
            guard let id = r.int("id") else { return nil }
            return (id, r.string("title") ?? "", HTML.plainText(r.string("full_content") ?? r.string("content") ?? ""))
        }
        let refresh = fill.compactMap { r -> (Int64, String)? in
            guard let id = r.int("id") else { return nil }
            return (id, HTML.plainText(r.string("full_content") ?? ""))
        }
        try? db.transaction {
            for (id, title, body) in add { try db.execute(Self.ftsInsert, id, title, body, id); missing += 1 }
            for (id, body) in refresh {
                if !body.isEmpty { try db.execute("UPDATE articles_fts SET body = ? WHERE rowid = ?", body, id) }
                try db.execute("DELETE FROM search_fill WHERE article_id = ?", id); pages += 1
            }
            for r in orphans { if let id = r.int("article_id") { try db.execute("DELETE FROM search_fill WHERE article_id = ?", id) } }
        }
        return (missing, pages)
    }

    /// A search result: the article, and a few words of its text around the match, the matched
    /// words between \u{1} and \u{2}.
    public struct SearchHit: Sendable, Identifiable {
        public var article: ArticleSummary
        public var snippet: String
        /// Found through words close to the search (a typo), not the words themselves.
        public var similar = false
        public var id: Int64 { article.id }
    }

    /// ⌘K search: best matches first (a match in the title counts most, then author or feed, then
    /// the text). `titleOnly` looks in titles alone.
    public func searchArticles(_ raw: String, titleOnly: Bool = false, limit: Int = 30) -> [SearchHit] {
        guard let match = Self.ftsQuery(raw) else { return [] }
        let q = titleOnly ? "title : (\(match))" : match
        let sql = """
            SELECT \(Self.summaryColumns), snippet(articles_fts, 1, char(1), char(2), '…', 14) AS snip
            FROM articles_fts JOIN articles a ON a.id = articles_fts.rowid JOIN feeds f ON f.id = a.feed_id
            WHERE articles_fts MATCH ? AND a.muted = 0 AND f.removed_at IS NULL
            ORDER BY bm25(articles_fts, 10.0, 1.0, 4.0), a.published_at DESC LIMIT ?
            """
        var hits = ((try? db.query(sql, q, limit)) ?? []).map { SearchHit(article: summary($0), snippet: $0.string("snip") ?? "") }
        // Few results: add articles with words close to the search's, shown as similar.
        if hits.count < 5, let loose = similarQuery(raw) {
            let seen = Set(hits.map(\.id))
            let lq = titleOnly ? "title : (\(loose))" : loose
            for r in (try? db.query(sql, lq, limit)) ?? [] {
                var h = SearchHit(article: summary(r), snippet: r.string("snip") ?? "", similar: true)
                if seen.contains(h.id) { continue }
                h.similar = true
                hits.append(h)
                if hits.count >= limit { break }
            }
        }
        return hits
    }

    /// The search with each longer word widened to the index's words a typo or two away
    /// ("lighthose" also looks for "lighthouse"); nil when no word has a near neighbour.
    func similarQuery(_ raw: String) -> String? {
        let words = raw.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        var parts: [String] = [], widened = false
        for (i, w) in words.enumerated() {
            let q = TextFind.fold(w)
            guard q.count >= 4, let first = q.first else { parts.append("\"\(w)\"*"); continue }
            let k = TextFind.allowance(q.count)
            let rows = (try? db.query("""
                SELECT term FROM articles_fts_terms WHERE term >= ? AND term < ? AND length(term) BETWEEN ? AND ? ORDER BY cnt DESC LIMIT 4000
                """, String(first), String(first) + "\u{10FFFF}", q.count - k, q.count + (i == words.count - 1 ? 30 : k))) ?? []
            let near = rows.compactMap { $0.string("term") }
                .filter { TextFind.close(q, Array($0), prefix: i == words.count - 1) }
                .prefix(12)
            if near.isEmpty { parts.append("\"\(w)\"*"); continue }
            widened = true
            parts.append("(" + near.map { "\"\($0)\"" }.joined(separator: " OR ") + ")")
        }
        return widened ? parts.joined(separator: " ") : nil
    }

    // MARK: Tags

    public func tags() -> [Tag] {
        ((try? db.query("SELECT * FROM tags ORDER BY name COLLATE NOCASE")) ?? []).map { Tag(id: $0.int("id")!, name: $0.string("name") ?? "") }
    }

    @discardableResult
    public func tag(named raw: String) throws -> Int64 {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = try db.query("SELECT id FROM tags WHERE name = ?", name).first?.int("id") { return id }
        try db.execute("INSERT INTO tags(name) VALUES (?)", name)
        return db.lastInsertID
    }

    public func renameTag(_ id: Int64, to name: String) throws { try db.execute("UPDATE tags SET name = ? WHERE id = ?", name, id) }
    public func deleteTag(_ id: Int64) throws { try db.execute("DELETE FROM tags WHERE id = ?", id) }

    public func tags(forFeed id: Int64) -> [Tag] {
        ((try? db.query("SELECT t.* FROM tags t JOIN feed_tags ft ON ft.tag_id = t.id WHERE ft.feed_id = ? ORDER BY t.name COLLATE NOCASE", id)) ?? [])
            .map { Tag(id: $0.int("id")!, name: $0.string("name") ?? "") }
    }

    public func tags(forArticle id: Int64) -> [Tag] {
        ((try? db.query("SELECT t.* FROM tags t JOIN article_tags at ON at.tag_id = t.id WHERE at.article_id = ? ORDER BY t.name COLLATE NOCASE", id)) ?? [])
            .map { Tag(id: $0.int("id")!, name: $0.string("name") ?? "") }
    }

    public func setTags(forFeed id: Int64, names: [String]) throws {
        try db.transaction {
            try db.execute("DELETE FROM feed_tags WHERE feed_id = ?", id)
            for n in names where !n.trimmingCharacters(in: .whitespaces).isEmpty {
                try db.execute("INSERT OR IGNORE INTO feed_tags(feed_id, tag_id) VALUES (?, ?)", id, try tag(named: n))
            }
        }
    }

    public func setTags(forArticle id: Int64, names: [String]) throws {
        try db.transaction {
            try db.execute("DELETE FROM article_tags WHERE article_id = ?", id)
            for n in names where !n.trimmingCharacters(in: .whitespaces).isEmpty {
                try db.execute("INSERT OR IGNORE INTO article_tags(article_id, tag_id) VALUES (?, ?)", id, try tag(named: n))
            }
        }
    }

    // MARK: Smart Feeds

    public func smartFeeds() -> [SmartFeed] {
        ((try? db.query("SELECT * FROM smart_feeds ORDER BY sort, name COLLATE NOCASE")) ?? []).compactMap { r in
            guard let rule = SmartRule.from(json: r.string("rule") ?? "") else { return nil }
            return SmartFeed(id: r.int("id")!, name: r.string("name") ?? "", icon: r.string("icon") ?? "sparkle.magnifyingglass",
                             rule: rule, notify: r.bool("notify"))
        }
    }

    public struct SmartFeedCycleError: Error, CustomStringConvertible {
        public var description: String { "This smart feed would end up depending on itself. Remove the reference that loops back." }
    }

    @discardableResult
    public func saveSmartFeed(_ f: SmartFeed) throws -> Int64 {
        let others = Dictionary(smartFeeds().filter { $0.id != f.id }.map { ($0.id, $0.rule) }, uniquingKeysWith: { a, _ in a })
        if SmartFeedGraph.createsCycle(id: f.id > 0 ? f.id : -1, rule: f.rule, others: others) { throw SmartFeedCycleError() }
        if f.id > 0 {
            try db.execute("UPDATE smart_feeds SET name = ?, icon = ?, rule = ?, notify = ? WHERE id = ?",
                           f.name, f.icon, f.rule.json(), f.notify, f.id)
            return f.id
        }
        let sort = try db.scalarInt("SELECT COALESCE(MAX(sort), 0) + 1 FROM smart_feeds")
        let maxID = try db.scalarInt("SELECT COALESCE(MAX(id), 0) FROM articles")
        try db.execute("INSERT INTO smart_feeds(name, icon, rule, notify, sort, last_seen_id) VALUES (?, ?, ?, ?, ?, ?)",
                       f.name, f.icon, f.rule.json(), f.notify, sort, maxID)
        return db.lastInsertID
    }

    public func deleteSmartFeed(_ id: Int64) throws { try db.execute("DELETE FROM smart_feeds WHERE id = ?", id) }

    /// New matches since the last check, for notifications. Advances the marker.
    public func newSmartMatches(_ f: SmartFeed) -> [ArticleSummary] {
        let last = (try? db.scalarInt("SELECT last_seen_id FROM smart_feeds WHERE id = ?", f.id)) ?? 0
        let maxID = (try? db.scalarInt("SELECT COALESCE(MAX(id), 0) FROM articles")) ?? 0
        _ = try? db.execute("UPDATE smart_feeds SET last_seen_id = ? WHERE id = ?", maxID, f.id)
        guard maxID > last else { return [] }
        return articles(ArticleQuery(source: .smart(f.rule), limit: 50)).filter { $0.id > last }
    }

    // MARK: AI cache & usage

    public func aiCached(articleID: Int64, kind: String) -> String? {
        (try? db.query("SELECT result FROM ai_cache WHERE article_id = ? AND kind = ?", articleID, kind))?.first?.string("result")
    }

    public func aiStore(articleID: Int64, kind: String, model: String, result: String, now: Date = Date()) throws {
        try db.execute("INSERT OR REPLACE INTO ai_cache(article_id, kind, model, result, created_at) VALUES (?, ?, ?, ?, ?)",
                       articleID, kind, model, result, now)
    }

    /// Cached results for many articles at once (Priority sort reads a whole list).
    public func aiCached(articleIDs ids: [Int64], kind: String) -> [Int64: String] {
        guard !ids.isEmpty else { return [:] }
        var out: [Int64: String] = [:]
        for chunk in stride(from: 0, to: ids.count, by: 500).map({ Array(ids[$0..<min($0 + 500, ids.count)]) }) {
            let marks = chunk.map { _ in "?" }.joined(separator: ",")
            let rows = (try? db.query("SELECT article_id, result FROM ai_cache WHERE kind = ? AND article_id IN (\(marks))",
                                      args: [kind] + chunk.map { $0 as Any? })) ?? []
            for r in rows { if let id = r.int("article_id"), let s = r.string("result") { out[id] = s } }
        }
        return out
    }

    public func aiCachedModel(articleID: Int64, kind: String) -> String? {
        (try? db.query("SELECT model FROM ai_cache WHERE article_id = ? AND kind = ?", articleID, kind))?.first?.string("model")
    }

    /// Titles of the articles opened most recently, newest first.
    public func recentlyReadTitles(limit: Int = 15) -> [String] {
        ((try? db.query("SELECT title FROM articles WHERE opened_at IS NOT NULL AND title != '' ORDER BY opened_at DESC LIMIT ?", limit)) ?? [])
            .compactMap { $0.string("title") }
    }

    public func aiClearCache() throws { try db.execute("DELETE FROM ai_cache") }

    public static func monthKey(_ d: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: d)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    public func aiRecordUsage(input: Int, output: Int, now: Date = Date()) throws {
        try db.execute("""
            INSERT INTO ai_usage(month, requests, input_tokens, output_tokens) VALUES (?, 1, ?, ?)
            ON CONFLICT(month) DO UPDATE SET requests = requests + 1,
              input_tokens = input_tokens + excluded.input_tokens, output_tokens = output_tokens + excluded.output_tokens
            """, Self.monthKey(now), input, output)
    }

    public func aiUsage(now: Date = Date()) -> (requests: Int, inputTokens: Int, outputTokens: Int) {
        let r = (try? db.query("SELECT * FROM ai_usage WHERE month = ?", Self.monthKey(now)))?.first
        return (Int(r?.int("requests") ?? 0), Int(r?.int("input_tokens") ?? 0), Int(r?.int("output_tokens") ?? 0))
    }

    // MARK: Stats

    public func health(windowDays: Int = 90, now: Date = Date()) -> [FeedHealth] {
        let fromDay = Self.day(now) - Int64(windowDays)
        let sql = """
            SELECT f.id, f.title, f.url, f.site_url, f.subscribed_at, f.last_opened_at, f.last_posted_at,
              f.failing_since, f.last_error,
              (SELECT COALESCE(SUM(received), 0) FROM feed_stats s WHERE s.feed_id = f.id AND s.day > ?) AS rec,
              (SELECT COALESCE(SUM(opened), 0) FROM feed_stats s WHERE s.feed_id = f.id AND s.day > ?) AS opn,
              (SELECT COALESCE(SUM(opened), 0) FROM feed_stats s WHERE s.feed_id = f.id) AS opn_all,
              (SELECT COUNT(*) FROM articles a WHERE a.feed_id = f.id) AS cnt,
              (SELECT COALESCE(SUM(LENGTH(content) + LENGTH(preview) + COALESCE(LENGTH(full_content), 0)), 0)
                 FROM articles a WHERE a.feed_id = f.id) AS bytes
            FROM feeds f WHERE f.removed_at IS NULL AND f.kind = 0 ORDER BY f.title COLLATE NOCASE
            """
        return ((try? db.query(sql, fromDay, fromDay)) ?? []).map { r in
            FeedHealth(feedID: r.int("id")!, title: r.string("title") ?? "", url: r.string("url") ?? "",
                       siteURL: r.string("site_url"), subscribedAt: r.date("subscribed_at") ?? now,
                       receivedInWindow: Int(r.int("rec") ?? 0), openedInWindow: Int(r.int("opn") ?? 0),
                       openedTotal: Int(r.int("opn_all") ?? 0),
                       lastOpenedAt: r.date("last_opened_at"), lastPostedAt: r.date("last_posted_at"),
                       failingSince: r.date("failing_since"), lastError: r.string("last_error"),
                       articleCount: Int(r.int("cnt") ?? 0), storageBytes: Int(r.int("bytes") ?? 0))
        }
    }

    /// Posts per week over the last `days`, from article publish dates.
    public func postsPerWeek(feedID: Int64, days: Int = 90, now: Date = Date()) -> Double {
        let since = now.addingTimeInterval(-Double(days) * 86_400)
        let n = (try? db.scalarInt("SELECT COUNT(*) FROM articles WHERE feed_id = ? AND published_at >= ?", feedID, since)) ?? 0
        return Double(n) / (Double(days) / 7)
    }

    public static func frequencyLabel(perWeek: Double) -> String {
        if perWeek <= 0 { return "No recent posts" }
        if perWeek >= 14 { return "~\(Int((perWeek / 7).rounded()))/day" }
        if perWeek >= 1 { return "~\(Int(perWeek.rounded()))/week" }
        let perMonth = perWeek * 30 / 7
        if perMonth >= 1 { return "~\(Int(perMonth.rounded()))/month" }
        return "Less than monthly"
    }

    // MARK: Retention & housekeeping

    /// Delete read articles older than the retention window. Never touches starred or tagged
    /// articles. Per-collection overrides win over `defaultDays`; 0 = keep forever.
    @discardableResult
    public func applyRetention(defaultDays: Int, now: Date = Date()) throws -> Int {
        let cols = collections()
        var deleted = 0
        try db.transaction {
            for c in cols {
                let days = c.retentionDays ?? defaultDays
                guard days > 0 else { continue }
                let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
                let filter = """
                    FROM articles WHERE read = 1 AND starred = 0 AND published_at < ?
                      AND feed_id IN (SELECT id FROM feeds WHERE collection_id = ? AND kind = 0)
                      AND NOT EXISTS (SELECT 1 FROM article_tags t WHERE t.article_id = articles.id)
                    """
                try db.execute("INSERT OR IGNORE INTO tombstones(feed_id, guid, deleted_at) SELECT feed_id, guid, ? \(filter)", now, cutoff, c.id)
                deleted += try db.execute("DELETE \(filter)", cutoff, c.id)
            }
            // Tombstones only need to outlive what feeds still carry.
            try db.execute("DELETE FROM tombstones WHERE by_reader = 0 AND deleted_at < ?", now.addingTimeInterval(-400 * 86_400))
            try pruneDeleted(now: now)
        }
        return deleted
    }

    @discardableResult
    public func clearFullText(olderThanDays days: Int, now: Date = Date()) throws -> Int {
        guard days > 0 else { return 0 }   // 0 = keep forever
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        return try db.execute("UPDATE articles SET full_content = NULL, full_fetched_at = NULL WHERE full_content IS NOT NULL AND starred = 0 AND full_fetched_at < ?", cutoff)
    }

    public func vacuum() throws { try db.execute("VACUUM") }

    public func articleCount() -> Int { Int((try? db.scalarInt("SELECT COUNT(*) FROM articles")) ?? 0) }

    public func articleCount(feedID: Int64) -> (all: Int, starred: Int) {
        (Int((try? db.scalarInt("SELECT COUNT(*) FROM articles WHERE feed_id = ?", feedID)) ?? 0),
         Int((try? db.scalarInt("SELECT COUNT(*) FROM articles WHERE feed_id = ? AND starred = 1", feedID)) ?? 0))
    }

    public func fileSize() -> Int64 {
        guard db.path != ":memory:" else { return 0 }
        let fm = FileManager.default
        return [db.path, db.path + "-wal", db.path + "-shm"].reduce(0) { n, p in
            n + ((try? fm.attributesOfItem(atPath: p)[.size] as? Int64) ?? 0)
        }
    }

    // MARK: OPML

    /// The subscription tree as OPML nodes (optionally limited to some feeds).
    public func opmlTree(only feedIDs: Set<Int64>? = nil) -> [OPMLNode] {
        let cols = collections()
        let fs = feeds().filter { feedIDs?.contains($0.id) ?? true }
        func node(_ c: FeedCollection) -> OPMLNode? {
            let kids = cols.filter { $0.parentID == c.id }.compactMap(node)
            let feeds = fs.filter { $0.collectionID == c.id }.map {
                OPMLNode(title: $0.displayTitle, feedURL: $0.url, siteURL: $0.siteURL)
            }
            let all = kids + feeds
            return all.isEmpty ? nil : OPMLNode(title: c.name, children: all)
        }
        var roots: [OPMLNode] = []
        for c in cols where c.parentID == nil {
            guard let n = node(c) else { continue }
            if c.isSystem { roots.append(contentsOf: n.children) } else { roots.append(n) }
        }
        return roots
    }

    /// Import an OPML tree: folders become collections (matched by name), new feeds are added
    /// without items (refresh fills them). Returns ids of feeds added.
    @discardableResult
    public func importOPML(_ nodes: [OPMLNode], now: Date = Date()) throws -> [Int64] {
        var added: [Int64] = []
        func collectionID(path: [String]) throws -> Int64 {
            var parent: Int64? = nil
            var id = unsortedID
            for name in path {
                let existing = collections().first { $0.parentID == parent && $0.name.caseInsensitiveCompare(name) == .orderedSame && !$0.isSystem }
                id = try existing?.id ?? createCollection(name: name, parentID: parent)
                parent = id
            }
            return id
        }
        for root in nodes {
            for (path, n) in root.flattened() {
                guard let url = n.feedURL, feed(url: url) == nil else { continue }
                var p = ParsedFeed(); p.title = n.title; p.siteURL = n.siteURL
                added.append(try addFeed(url: url, parsed: p, collectionID: try collectionID(path: path), now: now))
            }
        }
        return added
    }
}

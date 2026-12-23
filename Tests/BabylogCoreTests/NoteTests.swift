import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Notes")
struct NoteTests {
    private let nine = utc(2026, 3, 10, 9)

    @Test("A Note is logged at a time with its text, and both can be edited afterwards")
    func logAndEdit() throws {
        let phone = try Phone(now: nine)
        let robin = try phone.addBaby()

        let note = try phone.log.logNote(for: robin.id, "First smile", at: utc(2026, 3, 10, 8, 30))

        #expect(note.payload == .note(Note(at: utc(2026, 3, 10, 8, 30))))
        #expect(note.notes == "First smile")
        #expect(!note.payload.isRunning)
        #expect(note.payload.timerKind == nil)
        #expect(note.payload.endedAt == utc(2026, 3, 10, 8, 30))

        let edited = try phone.log.updateEntry(note.id) {
            $0.payload = .note(Note(at: utc(2026, 3, 10, 8)))
            $0.notes = "First real smile"
        }
        #expect(try phone.log.entries(for: robin.id, kind: .note) == [edited])
        #expect(edited.notes == "First real smile")
        #expect(edited.startedAt == utc(2026, 3, 10, 8))
    }

    @Test("A Note records something that already happened, so its time can't be in the future, when logged or edited")
    func inFuture() throws {
        let phone = try Phone(now: nine)
        let robin = try phone.addBaby()

        #expect(throws: TimerError.inFuture) { try phone.log.logNote(for: robin.id, "Later", at: utc(2026, 3, 10, 9, 1)) }
        let note = try phone.log.logNote(for: robin.id, "Now")
        #expect(throws: TimerError.inFuture) {
            try phone.log.updateEntry(note.id) { $0.payload = .note(Note(at: utc(2026, 3, 10, 10))) }
        }
        #expect(throws: TimerError.notATimer) { try phone.log.perform(.end, on: note.id) }
    }

    @Test("One Member moving a Note's time while another rewrites its text keeps both changes")
    func concurrentEdit() {
        let base = Entry(babyID: BabyID(), payload: .note(Note(at: nine)), notes: "Smiled", loggedBy: mum, lastEditedBy: mum, createdAt: nine)
        var latest = base
        latest.notes = "Smiled at Dad"
        let edit = EntryEdit(payload: .note(Note(at: utc(2026, 3, 10, 8, 45))), notes: "Smiled")

        let merged = edit.merged(from: base, onto: latest)

        #expect(merged.payload == .note(Note(at: utc(2026, 3, 10, 8, 45))))
        #expect(merged.notes == "Smiled at Dad")
    }

    @Test("Two Members logging the same Note minutes apart are flagged, but two different Notes are not")
    func duplicates() {
        func note(_ text: String, at minute: Int, by member: MemberID) -> Entry {
            let at = utc(2026, 3, 10, 9, minute)
            return Entry(babyID: BabyID(rawValue: "robin"), payload: .note(Note(at: at)), notes: text, loggedBy: member, lastEditedBy: member, createdAt: at)
        }
        let mums = note("Rolled over!", at: 0, by: mum)
        let dads = note("  rolled over! ", at: 3, by: dad)

        #expect(Entry.likelyDuplicates(among: [mums, dads]) == [mums.id, dads.id])
        #expect(Entry.likelyDuplicates(among: [mums, note("Pediatrician called back", at: 2, by: dad)]).isEmpty)
    }

    @Test("A Note's Quick action is built in, opens the editor from a long-press or a widget, and logs nothing on its own")
    func quickAction() throws {
        let phone = try Phone(now: nine)
        let robin = try phone.addBaby()

        #expect(QuickAction(storageKey: "note") == .note)
        #expect(QuickAction.note.storageKey == "note")
        #expect(QuickAction.note.kind == .note)
        #expect(QuickAction.builtIn.contains(.note))
        #expect(QuickAction.note.timerKind == nil)
        #expect(QuickAction.note.sides(style: LoggingStyle()).isEmpty)
        #expect(LoggingStyle.Kind(.note, categories: []) == nil)
        #expect(EntryPayload.note(Note(at: nine)).quickAction == .note)
        #expect(try phone.log.newEntry(.note, style: LoggingStyle(), for: robin.id) == .note(Note(at: nine)))
        #expect(try phone.log.longPress(.note, style: LoggingStyle(), for: robin.id) == .openEditor)
        #expect(try phone.log.logNow(.note, style: LoggingStyle(), for: robin.id) == .openEditor)
        #expect(try phone.log.entries(for: robin.id).isEmpty)
    }

    @Test("A Log widget that fits six keeps its six defaults, and one that fits more shows Note last")
    func widgetDefaults() {
        let six = LogWidgetActions.shown(chosen: nil, categories: [], medications: [], capacity: 6)
        let more = LogWidgetActions.shown(chosen: nil, categories: [], medications: [], capacity: 9)

        #expect(six == [.breastfeed, .bottle, .diaper, .sleep, .pumping, .measurement])
        #expect(more == six + [.note])
    }

    @Test("A Note is left out of daily tallies")
    func notCounted() throws {
        let phone = try Phone(now: nine)
        let robin = try phone.addBaby()
        try phone.log.logNote(for: robin.id, "Teething, I think")

        let summary = DaySummary(of: DateInterval(start: utc(2026, 3, 10), end: utc(2026, 3, 11)), entries: try phone.log.entries(for: robin.id), categories: [])
        #expect(summary == DaySummary(of: DateInterval(start: utc(2026, 3, 10), end: utc(2026, 3, 11)), entries: [], categories: []))
    }

    @Test("A Note survives an Export as a Notes.csv row and restores from the complete file")
    func exportAndRestore() throws {
        let phone = try Phone(now: nine)
        let robin = try phone.addBaby()
        try phone.log.logNote(for: robin.id, "Said \"ah-goo\", twice", at: utc(2026, 3, 9, 14, 15))

        let files = try phone.log.exportFiles(of: phone.family.id, timeZone: TimeZone(identifier: "UTC")!)
        let notes = try #require(files.first { $0.name == "Notes.csv" })
        #expect(String(decoding: notes.data, as: UTF8.self) == """
        Baby,Time,Time (ISO 8601),Notes,Logged by,Imported\r
        Robin,2026-03-09 14:15:00,2026-03-09T14:15:00Z,"Said ""ah-goo"", twice",Mum,No\r

        """)

        let archive = try phone.log.archive(of: phone.family.id)
        let written = try JSONSerialization.jsonObject(with: try archive.encoded()) as? [String: Any]
        #expect(written?["version"] as? Int == FamilyArchive.currentVersion)
        let entry = try #require((written?["entries"] as? [[String: Any]])?.first)
        #expect(entry["kind"] as? String == "note")
        #expect(entry["details"] as? [String: String] == ["at": "2026-03-09T14:15:00.000Z"])

        let restored = try Phone(now: nine)
        try restored.log.restore(try FamilyArchive.decode(try archive.encoded()), into: restored.family.id)
        let baby = try #require(try restored.log.babies(in: restored.family.id).first)
        let note = try #require(try restored.log.entries(for: baby.id, kind: .note).first)
        #expect(note.payload == .note(Note(at: utc(2026, 3, 9, 14, 15))))
        #expect(note.notes == "Said \"ah-goo\", twice")
    }

    @Test("A file from before Notes still restores")
    func restoresVersionFour() throws {
        let json = """
        {"format": "babylog.family", "version": 4, "exportedAt": "2026-03-10T09:00:00Z",
         "family": {"id": "f", "name": "x", "settings": {"timerLimits": {}}}, "members": [], "customCategories": [], "medications": [],
         "babies": [{"id": "b", "name": "Kit", "birthDate": "2026-01-05T00:00:00Z", "sex": "male"}],
         "entries": [{"id": "e", "babyID": "b", "kind": "diaper", "loggedBy": "m", "createdAt": "2026-03-09T11:00:00Z",
                      "details": {"at": "2026-03-09T11:00:00Z", "contents": "wet"}}]}
        """
        let phone = try Phone()

        let summary = try phone.log.restore(try FamilyArchive.decode(Data(json.utf8)), into: phone.family.id)

        #expect(summary.entries == 1)
    }
}

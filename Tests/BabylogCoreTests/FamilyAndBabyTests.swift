import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Family and Babies")
struct FamilyAndBabyTests {
    @Test("Opening babylog for the first time creates a Family with the Member in it")
    func firstLaunchCreatesFamily() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 9))

        #expect(phone.family.name == "Home")
        #expect(phone.family.createdAt == utc(2026, 3, 10, 9))
        #expect(try phone.log.families() == [phone.family])
        #expect(try phone.log.members(in: phone.family.id) == [Member(id: mum, familyID: phone.family.id, displayName: "Mum")])
    }

    @Test("Opening babylog again keeps the one Family")
    func secondLaunchKeepsFamily() throws {
        let phone = try Phone()

        let again = try phone.log.ensureFamily(named: "Another", memberDisplayName: "Mum")

        #expect(again == phone.family)
        #expect(try phone.log.families().count == 1)
    }

    @Test("A new Family starts with the default Timer limits")
    func defaultTimerLimits() throws {
        let limits = try Phone().family.settings.timerLimits

        #expect(limits.side == .seconds(45 * 60))
        #expect(limits.pumping == .seconds(40 * 60))
        #expect(limits.sleep == .seconds(4 * 60 * 60))
    }

    @Test("A Family can turn a Timer limit off and set a Family default")
    func changingFamilySettings() throws {
        let phone = try Phone()

        try phone.log.updateFamily(phone.family.id) {
            $0.settings.timerLimits.sleep = nil
            $0.settings.bottleContentsDefault = .formula
            $0.settings.diaperContentsDefault = .both
        }

        let settings = try #require(try phone.log.family(phone.family.id)).settings
        #expect(settings.timerLimits.sleep == nil)
        #expect(settings.timerLimits.side == .seconds(45 * 60))
        #expect(settings.bottleContentsDefault == .formula)
        #expect(settings.diaperContentsDefault == .both)
    }

    @Test("A parent adds a Baby with a name, birth date, sex, and due date")
    func addBaby() throws {
        let phone = try Phone()

        let baby = try phone.log.addBaby(
            to: phone.family.id,
            name: "Robin",
            birthDate: utc(2026, 1, 5),
            sex: .female,
            dueDate: utc(2026, 2, 14)
        )

        let stored = try #require(try phone.log.baby(baby.id))
        #expect(stored.name == "Robin")
        #expect(stored.birthDate == utc(2026, 1, 5))
        #expect(stored.sex == .female)
        #expect(stored.dueDate == utc(2026, 2, 14))
        #expect(stored.familyID == phone.family.id)
    }

    @Test("A Family holds several Babies, oldest first")
    func severalBabies() throws {
        let phone = try Phone()
        let younger = try phone.addBaby("Sam", born: utc(2026, 1, 5))
        let older = try phone.addBaby("Alex", born: utc(2024, 6, 1))

        #expect(try phone.log.babies(in: phone.family.id) == [older, younger])
    }

    @Test("Editing a Baby changes only what the parent edited")
    func editBaby() throws {
        let phone = try Phone()
        let baby = try phone.addBaby("Robn")

        try phone.log.updateBaby(baby.id) {
            $0.name = "Robin"
            $0.dueDate = utc(2026, 2, 14)
        }

        let stored = try #require(try phone.log.baby(baby.id))
        #expect(stored.name == "Robin")
        #expect(stored.dueDate == utc(2026, 2, 14))
        #expect(stored.birthDate == baby.birthDate)
        #expect(stored.sex == baby.sex)
    }

    @Test("Saving a Baby draft after another Parent changes the birth date keeps both the new photo and the new birth date")
    func editBabyDraftKeepsAnotherParentsChange() throws {
        let phone = try Phone()
        let baby = try phone.addBaby("Robin", born: utc(2026, 1, 5))
        var draft = BabyDraft(editing: baby, now: phone.log.now)

        try phone.log.updateBaby(baby.id) { $0.birthDate = utc(2026, 1, 6) }

        let photo = BabyAvatar.photo(Data([0xFF, 0xD8, 0xFF]))
        draft.avatar = photo
        try phone.log.save(draft, in: phone.family.id)

        let stored = try #require(try phone.log.baby(baby.id))
        #expect(stored.birthDate == utc(2026, 1, 6))
        #expect(stored.avatar == photo)
    }

    @Test("Saving a Baby draft can clear optional fields without undoing another Parent's edit, and keeps optional fields another Parent set")
    func editBabyDraftOptionalFields() throws {
        let phone = try Phone()
        let baby = try phone.log.addBaby(
            to: phone.family.id,
            name: "Robin",
            birthDate: utc(2026, 1, 5),
            sex: .female,
            dueDate: utc(2026, 2, 14),
            avatar: .emoji("🐻"),
            birthTime: ClockTime(hour: 8, minute: 30)
        )
        var clearingDraft = BabyDraft(editing: baby, now: phone.log.now)

        try phone.log.updateBaby(baby.id) { $0.name = "Robyn" }

        clearingDraft.dueDate = nil
        clearingDraft.birthTime = nil
        clearingDraft.avatar = nil
        try phone.log.save(clearingDraft, in: phone.family.id)

        let cleared = try #require(try phone.log.baby(baby.id))
        #expect(cleared.name == "Robyn")
        #expect(cleared.dueDate == nil)
        #expect(cleared.birthTime == nil)
        #expect(cleared.avatar == nil)

        var untouchedOptionalsDraft = BabyDraft(editing: cleared, now: phone.log.now)
        try phone.log.updateBaby(baby.id) {
            $0.dueDate = utc(2026, 2, 20)
            $0.birthTime = ClockTime(hour: 9, minute: 15)
        }
        untouchedOptionalsDraft.sex = .male
        try phone.log.save(untouchedOptionalsDraft, in: phone.family.id)

        let kept = try #require(try phone.log.baby(baby.id))
        #expect(kept.sex == .male)
        #expect(kept.dueDate == utc(2026, 2, 20))
        #expect(kept.birthTime == ClockTime(hour: 9, minute: 15))
    }

    @Test("When both Parents change the same Baby field, the save being made wins while other concurrent changes stay")
    func editBabyDraftSameFieldSaveWins() throws {
        let phone = try Phone()
        let baby = try phone.addBaby("Robin", born: utc(2026, 1, 5))
        var draft = BabyDraft(editing: baby, now: phone.log.now)

        try phone.log.updateBaby(baby.id) {
            $0.birthDate = utc(2026, 1, 6)
            $0.name = "Robyn"
        }

        draft.birthDate = utc(2026, 1, 7)
        try phone.log.save(draft, in: phone.family.id)

        let stored = try #require(try phone.log.baby(baby.id))
        #expect(stored.birthDate == utc(2026, 1, 7))
        #expect(stored.name == "Robyn")
    }

    @Test("A Baby cannot join a Family that does not exist")
    func addBabyToUnknownFamily() throws {
        let phone = try Phone()
        let unknown = FamilyID()

        #expect(throws: StoreError.notFound(.family, id: unknown.rawValue)) {
            try phone.log.addBaby(to: unknown, name: "Robin", birthDate: utc(2026, 1, 5), sex: .male)
        }
    }

    @Test("A Member can change the name the Family sees")
    func renameMember() throws {
        let phone = try Phone()

        try phone.log.saveMember(Member(id: mum, familyID: phone.family.id, displayName: "Mama"))

        #expect(try phone.log.member(mum, in: phone.family.id)?.displayName == "Mama")
        #expect(try phone.log.members(in: phone.family.id).count == 1)
    }
}

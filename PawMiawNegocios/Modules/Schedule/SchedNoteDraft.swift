//
//  SchedNoteDraft.swift
//  PawMiawNegocios
//
//  What someone writes in a visit's note, kept on this phone until the server has exactly
//  that text: a server that doesn't answer, or the app closing in the seconds before it
//  saves itself, loses nothing. Kept per business, person and visit, in the same place as
//  Domicilio's (never backed up), and dropped at sign-out.
//

import Foundation

struct SchedNoteText: Codable, Equatable {
    var details = ""
    var summary = ""
    var internalNote = ""

    var isEmpty: Bool { [details, summary, internalNote].allSatisfy { Self.trimmed($0).isEmpty } }

    /// The same words: the server trims what it keeps.
    func same(_ other: SchedNoteText) -> Bool {
        Self.trimmed(details) == Self.trimmed(other.details)
            && Self.trimmed(summary) == Self.trimmed(other.summary)
            && Self.trimmed(internalNote) == Self.trimmed(other.internalNote)
    }

    /// The three boxes as one text, to paste somewhere else.
    var joined: String { [details, summary, internalNote].map(Self.trimmed).filter { !$0.isEmpty }.joined(separator: "\n\n") }

    nonisolated private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}

struct SchedNoteDraft: Codable, Equatable {
    /// Where what is kept stands against the note the server has now.
    enum Fit { case saved, current, changed }

    /// What was written and not confirmed yet (nil: nothing waits).
    var text: SchedNoteText?
    /// The note and revision it was written over (nil and 0: there was none).
    var recordId: String?
    var revision = 0
    /// The last text a save sent. When the server's note says exactly this, the save arrived and
    /// only its answer was lost: the note didn't change under anyone.
    var sent: SchedNoteText?
    /// Text that could not go on the note because someone else had changed it: kept to be copied.
    var aside: SchedNoteText?

    func fit(serverId: String?, serverRevision: Int, server: SchedNoteText) -> Fit {
        guard let text, !text.same(server) else { return .saved }
        if recordId == serverId && (serverId == nil || revision == serverRevision) { return .current }
        // Nothing is written in the one that is there: nobody's words are covered.
        if recordId == nil && server.isEmpty { return .current }
        if let sent, serverId != nil, recordId == nil || recordId == serverId, sent.same(server) { return .current }
        return .changed
    }

    // MARK: On this phone

    static func key(clinicId: String?, userId: String?, appointmentId: String) -> String? {
        guard let clinicId, let userId else { return nil }
        return "note.v1.\(clinicId).\(userId).\(appointmentId)"
    }

    static func read(_ key: String?) -> SchedNoteDraft? {
        guard let key, let data = SvcDeviceStore.read(key) else { return nil }
        return try? JSONDecoder().decode(SchedNoteDraft.self, from: data)
    }

    static func write(_ draft: SchedNoteDraft, _ key: String?) {
        guard let key else { return }
        SvcDeviceStore.write(key, draft.text == nil && draft.aside == nil ? nil : try? JSONEncoder().encode(draft))
    }
}

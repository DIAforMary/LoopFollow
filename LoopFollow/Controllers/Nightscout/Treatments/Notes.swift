// LoopFollow
// Notes.swift

import Foundation

extension MainViewController {
    // NS Note Response Processor
    func processNotes(entries: [[String: AnyObject]]) {
        // because it's a small array, we're going to destroy and reload every time.
        noteGraphData.removeAll()
        cgmSensorStates.removeAll()
        var lastFoundIndex = 0

        // Fork (libre-1min-display): the pump's brief suspend/resume while it
        // changes its basal program is one "Basal rate change" dot, not
        // "PumpSuspend"/"PumpResume" dots.
        let parsedNotes: [(date: Date, note: String)] = entries.compactMap { entry in
            guard let note = entry["notes"] as? String,
                  let date = NightscoutUtils.treatmentDate(from: entry) else { return nil }
            return (date, note)
        }
        let basalChangePumpNotes = BasalRateChange.pumpNoteDates(notes: parsedNotes, now: Date())

        for currentEntry in entries.reversed() {
            guard let currentEntry = currentEntry as? [String: AnyObject] else { continue }

            if let parsedDate = NightscoutUtils.treatmentDate(from: currentEntry) {
                let dateTimeStamp = parsedDate.timeIntervalSince1970

                guard let thisNote = currentEntry["notes"] as? String,
                      dateTimeStamp < (dateTimeUtils.getNowTimeIntervalUTC() + (60 * 60))
                else { continue }

                // Fork (libre-1min-display): Trio's old "Automatic insulin suspend
                // paused: manual bolus …" notes are not shown as dots.
                if thisNote.hasPrefix("Automatic insulin suspend paused") { continue }
                // Pod change start/end: shown as the yellow bar and band.
                if PumpSiteChange.isMarker(thisNote) { continue }
                if thisNote == PumpSuspension.suspendNote || thisNote == PumpSuspension.resumeNote,
                   basalChangePumpNotes.contains(parsedDate) { continue }
                // Trio's own "Basal rate change" notes are added below with the found ones.
                if BasalRateChange.isTrioNote(thisNote) { continue }

                if let state = CGMSensorState(note: thisNote, date: parsedDate) {
                    cgmSensorStates.append(state)
                    continue
                }

                let sgv = findNearestBGbyTime(needle: dateTimeStamp, haystack: bgData, startingIndex: lastFoundIndex)
                lastFoundIndex = sgv.foundIndex

                let dot = DataStructs.noteStruct(date: Double(dateTimeStamp), sgv: Int(sgv.sgv), note: thisNote)
                noteGraphData.append(dot)
            } else {
                print("Failed to parse date")
            }
        }

        // Fork (libre-1min-display): one dot per basal rate change.
        for change in BasalRateChange.changes(notes: parsedNotes, now: Date()) {
            let stamp = change.date.timeIntervalSince1970
            guard stamp < dateTimeUtils.getNowTimeIntervalUTC() + 60 * 60 else { continue }
            let sgv = findNearestBGbyTime(needle: stamp, haystack: bgData, startingIndex: 0)
            noteGraphData.append(DataStructs.noteStruct(date: stamp, sgv: Int(sgv.sgv), note: change.text))
        }
        noteGraphData.sort { $0.date < $1.date }

        if Storage.shared.graphOtherTreatments.value {
            updateNotes()
        }
        updateCGMSensorState()
    }

    /// Publishes the CGM state reported after the newest reading, if any.
    func updateCGMSensorState() {
        let latestBGDate = bgData.last.map { Date(timeIntervalSince1970: $0.date) }
        let active = CGMSensorState.active(in: cgmSensorStates, latestBGDate: latestBGDate)
        guard active != Observable.shared.cgmSensorState.value else { return }

        Observable.shared.cgmSensorState.value = active
        if let active {
            LogManager.shared.log(category: .nightscout, message: "CGM sensor state: \(active.name) at \(active.date)")
        } else {
            LogManager.shared.log(category: .nightscout, message: "CGM sensor state cleared")
        }
        #if !targetEnvironment(macCatalyst)
            LiveActivityManager.shared.refreshFromCurrentState(reason: "cgmSensorState")
        #endif
    }
}

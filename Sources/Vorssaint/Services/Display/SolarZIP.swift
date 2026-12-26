// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

extension BrightnessSupport {
    struct SolarZIP {
        let latitude: Double
        let longitude: Double

        static func location(for zip: String) -> Self? {
            guard zip.utf8.count == 5, zip.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return locations[zip]
        }

        private static let locations: [String: Self] = {
            #if SWIFT_PACKAGE
            let bundle = Bundle.module
            #else
            let bundle = Bundle.main
            #endif
            guard let url = bundle.url(forResource: "solar-zip-coordinates", withExtension: "tsv"),
                  let table = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
            return locations(in: table)
        }()

        static func locations(in table: String) -> [String: Self] {
            var values: [String: Self] = [:]
            for row in table.split(whereSeparator: \.isNewline) where !row.hasPrefix("#") {
                let fields = row.split(separator: "\t")
                guard fields.count == 3, let lat = Double(fields[1]), let lon = Double(fields[2]) else { continue }
                values[String(fields[0])] = Self(latitude: lat, longitude: lon)
            }
            return values
        }

        /// NOAA's fractional-year estimate, using the ZIP's solar day and
        /// returning wall-clock minutes in the Mac's current time zone.
        func schedule(on date: Date, timeZone: TimeZone = .autoupdatingCurrent,
                      transitionMinutes: Int = WarmthSchedule.defaultTransitionMinutes) -> WarmthSchedule {
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = .gmt
            let solarDate = date.addingTimeInterval(longitude * 240)
            let ordinal = utc.ordinality(of: .day, in: .year, for: solarDate) ?? 1
            let days = utc.range(of: .day, in: .year, for: solarDate)?.count ?? 365
            let yearAngle = 2 * Double.pi * Double(ordinal - 1) / Double(days)
            let c = cos(yearAngle), s = sin(yearAngle)
            let c2 = cos(2 * yearAngle), s2 = sin(2 * yearAngle)
            let equation = 229.18 * (0.000075 + 0.001868 * c - 0.032077 * s - 0.014615 * c2 - 0.040849 * s2)
            let declination = 0.006918 - 0.399912 * c + 0.070257 * s - 0.006758 * c2 + 0.000907 * s2
                - 0.002697 * cos(3 * yearAngle) + 0.00148 * sin(3 * yearAngle)
            let radians = Double.pi / 180
            let lat = latitude * radians
            let ratio = (cos(90.833 * radians) - sin(lat) * sin(declination)) / (cos(lat) * cos(declination))
            if ratio <= -1 { return WarmthSchedule(start: 0, end: 0, constant: 0) }
            if ratio >= 1 { return WarmthSchedule(start: 0, end: 0, constant: 1) }

            let noon = 720 - 4 * longitude - equation
            let halfDay = 4 * acos(ratio) / radians
            let midnight = utc.startOfDay(for: solarDate)
            var local = utc
            local.timeZone = timeZone
            func clockMinute(_ utcMinute: Double) -> Int {
                let moment = midnight.addingTimeInterval(utcMinute * 60)
                return Int(WarmthSchedule.minute(of: moment, calendar: local).rounded()) % 1440
            }
            return WarmthSchedule(start: clockMinute(noon + halfDay), end: clockMinute(noon - halfDay),
                                  transitionMinutes: transitionMinutes)
        }
    }
}

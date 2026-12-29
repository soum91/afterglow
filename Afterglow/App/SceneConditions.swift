import Foundation
import CoreLocation

/// Runtime guard for arrival/departure scenes. Scheduled rules are evaluated by
/// Keystone; these conditions also apply to iOS geofence callbacks.
@MainActor
enum SceneConditions {
    private struct Forecast: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let cloud_cover: Int
        }
        let current: Current
    }

    static func evaluate(_ rule: SceneAutomation?, indoorC: Double?) async -> Bool {
        guard let rule else { return true }
        if rule.timeWindow {
            let components = Calendar.current.dateComponents([.hour, .minute], from: .now)
            let now = (components.hour ?? 0) * 60 + (components.minute ?? 0)
            let start = rule.windowStart, end = rule.windowEnd
            if start != end && !(start < end ? now >= start && now < end : now >= start || now < end) {
                return false
            }
        }

        let dark = rule.onlyWhenDark == true
        let needsWeather = dark || rule.onlyIfCloudy || rule.condition == .outsideAbove || rule.condition == .outsideBelow
        let weather = needsWeather ? await currentWeather() : nil
        if dark, let home = Geo.shared.home {
            let elevation = sunElevation(lat: home.lat, lon: home.lon, at: .now)
            if elevation >= ((weather?.cloud_cover ?? 0) >= 85 ? 6 : 1) { return false }
        }
        if rule.onlyIfCloudy && (weather?.cloud_cover ?? -1) < rule.cloudThreshold { return false }

        let threshold = rule.conditionTemperatureC
        switch rule.condition {
        case .none: return true
        case .roomAbove: return indoorC.map { $0 >= threshold } ?? false
        case .roomBelow: return indoorC.map { $0 <= threshold } ?? false
        case .outsideAbove: return weather.map { $0.temperature_2m >= threshold } ?? false
        case .outsideBelow: return weather.map { $0.temperature_2m <= threshold } ?? false
        }
    }

    /// NOAA solar elevation in degrees; matches the bridge's calculation.
    static func sunElevation(lat: Double, lon: Double, at date: Date) -> Double {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let c = utc.dateComponents([.year, .hour, .minute, .second], from: date)
        let yday = Double((utc.ordinality(of: .day, in: .year, for: date) ?? 1) - 1)
        let year = c.year ?? 2026
        let days = (year % 4 == 0) ? 366.0 : 365.0
        let hour = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60 + Double(c.second ?? 0) / 3600
        let g = 2 * Double.pi / days * (yday + (hour - 12) / 24)
        let eq = 229.18 * (0.000075 + 0.001868 * cos(g) - 0.032077 * sin(g) - 0.014615 * cos(2 * g) - 0.040849 * sin(2 * g))
        let dec = 0.006918 - 0.399912 * cos(g) + 0.070257 * sin(g) - 0.006758 * cos(2 * g)
            + 0.000907 * sin(2 * g) - 0.002697 * cos(3 * g) + 0.00148 * sin(3 * g)
        let ha = ((hour * 60 + eq + 4 * lon) / 4 - 180) * .pi / 180
        let phi = lat * .pi / 180
        let cosZ = sin(phi) * sin(dec) + cos(phi) * cos(dec) * cos(ha)
        return 90 - acos(max(-1, min(1, cosZ))) * 180 / .pi
    }

    private static func currentWeather() async -> Forecast.Current? {
        guard let home = Geo.shared.home else { return nil }
        var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        url?.queryItems = [
            URLQueryItem(name: "latitude", value: String(home.lat)),
            URLQueryItem(name: "longitude", value: String(home.lon)),
            URLQueryItem(name: "current", value: "temperature_2m,cloud_cover"),
            URLQueryItem(name: "timezone", value: "UTC")
        ]
        guard let target = url?.url else { return nil }
        var request = URLRequest(url: target)
        request.timeoutInterval = 8
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let forecast = try? JSONDecoder().decode(Forecast.self, from: data) else { return nil }
        return forecast.current
    }
}

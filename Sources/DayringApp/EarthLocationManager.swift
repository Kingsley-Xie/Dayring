import Foundation
import CoreLocation

struct EarthCityPreset: Identifiable, Equatable {
    let id: String
    let name: String
    let group: String
    let latitude: Double
    let longitude: Double
    let timeZoneIDs: [String]
}

enum EarthCityCatalog {
    static let presets: [EarthCityPreset] = [
        // 中国主要城市
        EarthCityPreset(id: "shanghai",  name: "上海", group: "中国", latitude: 31.23, longitude: 121.47, timeZoneIDs: ["Asia/Shanghai", "Asia/Chongqing"]),
        EarthCityPreset(id: "beijing",   name: "北京", group: "中国", latitude: 39.90, longitude: 116.40, timeZoneIDs: ["Asia/Harbin"]),
        EarthCityPreset(id: "guangzhou", name: "广州", group: "中国", latitude: 23.13, longitude: 113.26, timeZoneIDs: []),
        EarthCityPreset(id: "shenzhen",  name: "深圳", group: "中国", latitude: 22.54, longitude: 114.06, timeZoneIDs: []),
        EarthCityPreset(id: "hangzhou",  name: "杭州", group: "中国", latitude: 30.27, longitude: 120.15, timeZoneIDs: []),
        EarthCityPreset(id: "chengdu",   name: "成都", group: "中国", latitude: 30.57, longitude: 104.07, timeZoneIDs: []),
        EarthCityPreset(id: "chongqing", name: "重庆", group: "中国", latitude: 29.56, longitude: 106.55, timeZoneIDs: []),
        EarthCityPreset(id: "nanjing",   name: "南京", group: "中国", latitude: 32.06, longitude: 118.80, timeZoneIDs: []),
        EarthCityPreset(id: "wuhan",     name: "武汉", group: "中国", latitude: 30.59, longitude: 114.31, timeZoneIDs: []),
        EarthCityPreset(id: "xian",      name: "西安", group: "中国", latitude: 34.34, longitude: 108.94, timeZoneIDs: []),
        EarthCityPreset(id: "hongkong",  name: "香港", group: "中国", latitude: 22.32, longitude: 114.17, timeZoneIDs: ["Asia/Hong_Kong"]),
        EarthCityPreset(id: "taipei",    name: "台北", group: "中国", latitude: 25.03, longitude: 121.57, timeZoneIDs: ["Asia/Taipei"]),

        // 全球主要城市
        EarthCityPreset(id: "tokyo",     name: "东京",   group: "全球", latitude: 35.68,  longitude: 139.65, timeZoneIDs: ["Asia/Tokyo"]),
        EarthCityPreset(id: "seoul",     name: "首尔",   group: "全球", latitude: 37.57,  longitude: 126.98, timeZoneIDs: ["Asia/Seoul"]),
        EarthCityPreset(id: "singapore", name: "新加坡", group: "全球", latitude: 1.35,   longitude: 103.82, timeZoneIDs: ["Asia/Singapore"]),
        EarthCityPreset(id: "bangkok",   name: "曼谷",   group: "全球", latitude: 13.76,  longitude: 100.50, timeZoneIDs: ["Asia/Bangkok"]),
        EarthCityPreset(id: "sydney",    name: "悉尼",   group: "全球", latitude: -33.87, longitude: 151.21, timeZoneIDs: ["Australia/Sydney"]),
        EarthCityPreset(id: "auckland",  name: "奥克兰", group: "全球", latitude: -36.85, longitude: 174.76, timeZoneIDs: ["Pacific/Auckland"]),
        EarthCityPreset(id: "dubai",     name: "迪拜",   group: "全球", latitude: 25.20,  longitude: 55.27,  timeZoneIDs: ["Asia/Dubai"]),
        EarthCityPreset(id: "london",    name: "伦敦",   group: "全球", latitude: 51.51,  longitude: -0.13,  timeZoneIDs: ["Europe/London"]),
        EarthCityPreset(id: "paris",     name: "巴黎",   group: "全球", latitude: 48.86,  longitude: 2.35,   timeZoneIDs: ["Europe/Paris"]),
        EarthCityPreset(id: "berlin",    name: "柏林",   group: "全球", latitude: 52.52,  longitude: 13.41,  timeZoneIDs: ["Europe/Berlin"]),
        EarthCityPreset(id: "zurich",    name: "苏黎世", group: "全球", latitude: 47.38,  longitude: 8.54,   timeZoneIDs: ["Europe/Zurich"]),
        EarthCityPreset(id: "moscow",    name: "莫斯科", group: "全球", latitude: 55.76,  longitude: 37.62,  timeZoneIDs: ["Europe/Moscow"]),
        EarthCityPreset(id: "newyork",   name: "纽约",   group: "全球", latitude: 40.71,  longitude: -74.01, timeZoneIDs: ["America/New_York"]),
        EarthCityPreset(id: "sf",        name: "旧金山", group: "全球", latitude: 37.77,  longitude: -122.42, timeZoneIDs: ["America/Los_Angeles"]),
        EarthCityPreset(id: "la",        name: "洛杉矶", group: "全球", latitude: 34.05,  longitude: -118.24, timeZoneIDs: []),
        EarthCityPreset(id: "seattle",   name: "西雅图", group: "全球", latitude: 47.61,  longitude: -122.33, timeZoneIDs: []),
        EarthCityPreset(id: "toronto",   name: "多伦多", group: "全球", latitude: 43.65,  longitude: -79.38, timeZoneIDs: ["America/Toronto"]),
        EarthCityPreset(id: "vancouver", name: "温哥华", group: "全球", latitude: 49.28,  longitude: -123.12, timeZoneIDs: ["America/Vancouver"]),
        EarthCityPreset(id: "saopaulo",  name: "圣保罗", group: "全球", latitude: -23.55, longitude: -46.63, timeZoneIDs: ["America/Sao_Paulo"])
    ]

    static var chinaPresets: [EarthCityPreset] {
        presets.filter { $0.group == "中国" }
    }

    static var globalPresets: [EarthCityPreset] {
        presets.filter { $0.group == "全球" }
    }

    static func defaultForCurrentTimeZone() -> (name: String, latitude: Double, longitude: Double) {
        let tzID = TimeZone.current.identifier
        if let matched = presets.first(where: { $0.timeZoneIDs.contains(tzID) }) {
            return (matched.name, matched.latitude, matched.longitude)
        }
        let lon = max(-180.0, min(180.0, Double(TimeZone.current.secondsFromGMT()) / 3600.0 * 15.0))
        return ("时区位置", 30.0, lon)
    }

    static func nearestCityName(latitude: Double, longitude: Double) -> String? {
        var best: (name: String, dist: Double)? = nil
        for city in presets {
            let dLat = city.latitude - latitude
            let dLon = city.longitude - longitude
            let dist = hypot(dLat, dLon * cos(latitude * .pi / 180.0))
            if dist <= 1.4, (best == nil || dist < best!.dist) {
                best = (city.name, dist)
            }
        }
        return best?.name
    }

    static func formattedCoordinates(latitude: Double, longitude: Double) -> String {
        let latDir = latitude >= 0 ? "N" : "S"
        let lonDir = longitude >= 0 ? "E" : "W"
        return String(format: "%.2f°%@, %.2f°%@", abs(latitude), latDir, abs(longitude), lonDir)
    }

    static func parseCoordinatePair(latText: String, lonText: String) -> (latitude: Double, longitude: Double)? {
        let cleanLat = latText.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "°", with: "")
        let cleanLon = lonText.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "°", with: "")

        // Support pasting "23.13, 113.26" directly into the first field
        if cleanLon.isEmpty && cleanLat.contains(",") {
            let parts = cleanLat.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2,
                  let lat = parseSignedDegree(parts[0], positiveSuffix: "N", negativeSuffix: "S"),
                  let lon = parseSignedDegree(parts[1], positiveSuffix: "E", negativeSuffix: "W") else {
                return nil
            }
            guard lat >= -80.0 && lat <= 80.0 && lon >= -180.0 && lon <= 180.0 else { return nil }
            return (lat, lon)
        }

        guard let lat = parseSignedDegree(cleanLat, positiveSuffix: "N", negativeSuffix: "S"),
              let lon = parseSignedDegree(cleanLon, positiveSuffix: "E", negativeSuffix: "W"),
              lat >= -80.0 && lat <= 80.0 && lon >= -180.0 && lon <= 180.0 else {
            return nil
        }
        return (lat, lon)
    }

    private static func parseSignedDegree(_ raw: String, positiveSuffix: String, negativeSuffix: String) -> Double? {
        let upper = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !upper.isEmpty else { return nil }
        if upper.hasSuffix(positiveSuffix) {
            return Double(upper.dropLast().trimmingCharacters(in: .whitespaces)).map { abs($0) }
        }
        if upper.hasSuffix(negativeSuffix) {
            return Double(upper.dropLast().trimmingCharacters(in: .whitespaces)).map { -abs($0) }
        }
        return Double(upper)
    }
}

/// Strictly lazy, on-demand single-shot CoreLocation requester.
/// Never initializes CLLocationManager or triggers permission prompts until explicitly invoked.
@MainActor
final class CoreLocationRequester: NSObject, CLLocationManagerDelegate {
    private var manager: CLLocationManager? = nil
    private var completion: ((Result<(latitude: Double, longitude: Double), Error>) -> Void)? = nil
    private var timeoutWorkItem: DispatchWorkItem? = nil

    enum LocationRequestError: LocalizedError {
        case denied
        case unavailable
        case timeout

        var errorDescription: String? {
            switch self {
            case .denied:
                return "未获得系统定位权限，可在下方选择城市或直接填写经纬度"
            case .unavailable:
                return "无法获取当前位置，可在下方选择城市或手动输入坐标"
            case .timeout:
                return "定位超时，建议直接选择常用城市或粘贴经纬度"
            }
        }
    }

    func requestOnce(completion: @escaping (Result<(latitude: Double, longitude: Double), Error>) -> Void) {
        finishWithResult(nil) // Cancel any stale pending request cleanly

        self.completion = completion
        let mgr = CLLocationManager()
        mgr.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        mgr.delegate = self
        self.manager = mgr

        let work = DispatchWorkItem { [weak self] in
            self?.finishWithResult(.failure(LocationRequestError.timeout))
        }
        self.timeoutWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 10.0, execute: work)

        switch mgr.authorizationStatus {
        case .notDetermined:
            mgr.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorized:
            mgr.requestLocation()
        case .denied, .restricted:
            finishWithResult(.failure(LocationRequestError.denied))
        @unknown default:
            finishWithResult(.failure(LocationRequestError.unavailable))
        }
    }

    private func finishWithResult(_ result: Result<(latitude: Double, longitude: Double), Error>?) {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        manager?.stopUpdatingLocation()
        manager?.delegate = nil
        manager = nil
        let cb = completion
        completion = nil
        if let result {
            cb?(result)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self, self.manager === manager else { return }
            switch status {
            case .authorizedAlways, .authorized:
                manager.requestLocation()
            case .denied, .restricted:
                self.finishWithResult(.failure(LocationRequestError.denied))
            case .notDetermined:
                break
            @unknown default:
                self.finishWithResult(.failure(LocationRequestError.unavailable))
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coord = locations.last?.coordinate else {
            Task { @MainActor [weak self] in
                guard let self, self.manager === manager else { return }
                self.finishWithResult(.failure(LocationRequestError.unavailable))
            }
            return
        }
        let lat = coord.latitude
        let lon = coord.longitude
        Task { @MainActor [weak self] in
            guard let self, self.manager === manager else { return }
            self.finishWithResult(.success((latitude: lat, longitude: lon)))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.manager === manager else { return }
            if let clErr = error as? CLError, clErr.code == .denied {
                self.finishWithResult(.failure(LocationRequestError.denied))
            } else {
                self.finishWithResult(.failure(LocationRequestError.unavailable))
            }
        }
    }
}

#if DEBUG
import Foundation

/// Görsel kontrol: gerçek hesap veya backend kullanılmaz, mutation kapalıdır.
enum AdminPreview {
  static func response(_ method: String, _ path: String) throws -> Data {
    guard method == "GET" else { throw APIError.network(URLError(.notConnectedToInternet)) }
    let roles = [["id": "preview-admin", "name": "admin"], ["id": "preview-role", "name": "user"], ["id": "preview-editor", "name": "editor"]]
    let user: [String: Any] = ["id": "preview-user", "email": "preview@example.invalid", "username": "ornek",
      "firstName": "Örnek", "lastName": "Kullanıcı", "roles": ["user"], "isActive": true, "isPremium": true,
      "premiumUntil": "2027-10-18T00:00:00Z"]
    let value: Any
    if path == "/admin/dashboard" {
      value = ["users": ["total": 128, "active": 120, "inactive": 8], "sessions": ["active": 42],
        "organizations": ["total": 2, "usersInOrgs": 57, "items": [["id": "o1", "name": "Örnek Dernek", "logoUrl": NSNull(), "members": 41], ["id": "o2", "name": "Yardım Derneği", "logoUrl": NSNull(), "members": 16]]]]
    } else if path.hasPrefix("/admin/presence") {
      value = ["success": true, "data": ["total": 128, "activeDays": 30, "points": [
        ["lat": 41.0, "lon": 29.0, "country": "TR", "city": "İstanbul", "count": 42], ["lat": 52.5, "lon": 13.4, "country": "DE", "city": "Berlin", "count": 12],
        ["lat": 24.7, "lon": 46.7, "country": "SA", "city": "Riyad", "count": 7]], "countries": [["country": "TR", "count": 110], ["country": "DE", "count": 12], ["country": "SA", "count": 6]]]]
    } else if path == "/admin/roles" { value = roles }
    else if path.hasPrefix("/admin/hatim-group-reports") {
      value = ["data": ["items": [["id": "preview-report", "groupId": "preview-group", "groupName": "Örnek grup", "currentName": "Örnek grup", "reason": "name", "memberCount": 4, "createdAt": "2026-11-07T10:00:00Z"]]]]
    }
    else if path.hasSuffix("/sessions") { value = ["sessions": [["id": "preview-session"]]] }
    else if path.contains("/admin/users?") {
      let search = URLComponents(string: "https://preview.invalid" + path)?.queryItems?.first { $0.name == "search" }?.value ?? ""
      let matches = search.isEmpty || "Örnek Kullanıcı ornek preview@example.invalid".localizedCaseInsensitiveContains(search)
      value = ["users": matches ? [user] : [], "total": matches ? 1 : 0, "page": 1, "totalPages": 1]
    } else { value = ["user": user] }
    return try JSONSerialization.data(withJSONObject: value)
  }
}
#endif

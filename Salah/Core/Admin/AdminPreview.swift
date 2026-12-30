#if DEBUG
import Foundation

/// Görsel kontrol: gerçek hesap veya backend kullanılmaz, mutation kapalıdır.
enum AdminPreview {
  static func response(_ method: String, _ path: String) throws -> Data {
    guard method == "GET" else { throw APIError.network(URLError(.notConnectedToInternet)) }
    let roles = [["id": "preview-admin", "name": "admin"], ["id": "preview-role", "name": "user"], ["id": "preview-editor", "name": "editor"]]
    let orgs: [[String: Any]] = [
      ["id": "o1", "name": "Örnek Dernek", "logoUrl": NSNull(), "role": "teacher", "status": "active", "joinedAt": "2026-12-12T09:00:00Z"],
      ["id": "o2", "name": "Yardım Derneği", "logoUrl": NSNull(), "role": "member", "status": "pending", "joinedAt": "2026-12-10T09:00:00Z"]]
    let user: [String: Any] = ["organizations": orgs, "id": "preview-user", "email": "preview@example.invalid", "username": "ornek",
      "firstName": "Örnek", "lastName": "Kullanıcı", "roles": ["user", "editor"], "isActive": true, "isPremium": true, "country": "TR", "createdAt": "2026-12-12T09:00:00Z",
      "premiumUntil": "2027-10-18T00:00:00Z"]
    let value: Any
    if path == "/admin/dashboard" {
      value = ["users": ["total": 128, "active": 120, "inactive": 8, "last24h": 6], "sessions": ["active": 42],
        "organizations": ["total": 2, "usersInOrgs": 57, "items": [["id": "o1", "name": "Örnek Dernek", "logoUrl": NSNull(), "members": 41, "pending": 2], ["id": "o2", "name": "Yardım Derneği", "logoUrl": NSNull(), "members": 16, "pending": 0]]]]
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
      let org = URLComponents(string: "https://preview.invalid" + path)?.queryItems?.first { $0.name == "org" }?.value
      let guest: [String: Any] = ["organizations": [[String: Any]](), "id": "preview-guest", "email": "misafir@example.invalid", "username": "misafir",
        "firstName": "Misafir", "lastName": "Kişi", "roles": ["user"], "isActive": false, "isPremium": false, "country": "DE", "createdAt": "2026-11-20T09:00:00Z"]
      let guestMatches = (search.isEmpty || "Misafir Kişi misafir misafir@example.invalid".localizedCaseInsensitiveContains(search)) && (org == nil || org == "" || org == "none")
      var shown = user
      if org == "none" { shown["organizations"] = [[String: Any]]() }
      else if let org, org != "" { shown["organizations"] = orgs.filter { ($0["id"] as? String) == org } }
      var list: [[String: Any]] = matches ? [shown] : []
      if guestMatches { list.append(guest) }
      value = ["users": list, "total": list.count, "page": 1, "totalPages": 1]
    } else { value = ["user": user] }
    return try JSONSerialization.data(withJSONObject: value)
  }
}
#endif

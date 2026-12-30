import Foundation

extension ProviderReader {
    static let tableType = "application/json;as=Table;g=meta.k8s.io;v=v1"

    // Only server-rendered summaries. A 406 error never falls back to manifests.
    // The server's partial metadata supplies stable UIDs, not labels or annotations.
    private struct WorkloadRow {
        let uid: String
        let name: String
        let status: String
        let node: String?
        let ready: String?
    }

    private func table(_ path: [String], namespace: String? = nil) async throws -> [WorkloadRow] {
        var rows = [WorkloadRow]()
        var cursor: String?
        var seen = Set<String>()
        var version: String?
        var total: Int?
        for _ in 1...6 {
            var parameters = ["limit": "100", "includeObject": "Metadata"]
            parameters["continue"] = cursor
            guard let table = try await get(path, parameters) as? ProviderRow,
                  table.exact("kind") == "Table", table.exact("apiVersion") == "meta.k8s.io/v1",
                  let meta = table["metadata"] as? ProviderRow,
                  let current = meta.exact("resourceVersion"), version == nil || current == version else {
                throw ProviderIssue.format
            }
            version = current
            let columns = try table.rows("columnDefinitions")
            let fields = columns.compactMap { $0.exact("name")?.lowercased() }
            let page = try table.rows("rows")
            guard fields.count == columns.count, fields.count <= 64, Set(fields).count == fields.count,
                  fields.contains("name"), fields.contains("status"),
                  namespace == nil || fields.contains("node") else { throw ProviderIssue.format }
            guard page.count <= 100, rows.count + page.count <= 511 else { throw ProviderIssue.limit }
            for item in page {
                try Task.checkCancellation()
                guard let cells = item["cells"] as? [Any], cells.count == fields.count,
                      let object = item["object"] as? ProviderRow,
                      object.exact("kind") == "PartialObjectMetadata",
                      let identity = object["metadata"] as? ProviderRow, let uid = identity.exact("uid"),
                      identity.exact("namespace") == namespace else { throw ProviderIssue.format }
                let values = Dictionary(uniqueKeysWithValues: zip(fields, cells))
                guard let name = values["name"] as? String, name == identity["name"] as? String,
                      !name.isEmpty, name == clean(name, limit: 253),
                      let status = values.exact("status") else { throw ProviderIssue.format }
                let placement = values["node"] as? String
                if let placement, placement != clean(placement, limit: 253) { throw ProviderIssue.format }
                rows.append(WorkloadRow(uid: uid, name: name, status: status,
                                        node: placement, ready: values.exact("ready")))
            }
            if meta["remainingItemCount"] != nil {
                guard let count = meta.exact("remainingItemCount").flatMap(Int.init),
                      count >= 0, count <= 511 - rows.count,
                      total == nil || total == count + rows.count else { throw ProviderIssue.format }
                total = count + rows.count
            }
            if meta["continue"] == nil || meta["continue"] as? String == "" {
                guard total == nil || total == rows.count else { throw ProviderIssue.format }
                return rows
            }
            // The API's URL-safe base64 cursor is a query value on this exact
            // route. No path, host, headers or credentials come from the response.
            guard let token = meta["continue"] as? String, (1...4096).contains(token.utf8.count),
                  token.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) ||
                      (97...122).contains($0) || [45, 61, 95].contains($0) }),
                  !page.isEmpty, seen.insert(token).inserted else { throw ProviderIssue.format }
            cursor = token
        }
        throw ProviderIssue.limit
    }

    func kubernetes() async throws {
        let nodes = try await table(["api", "v1", "nodes"])
        let pods = try await table(["api", "v1", "namespaces", profile.scope, "pods"], namespace: profile.scope)
        var placements = [String: String]()
        for row in nodes {
            let unit = id("node", row.uid)
            guard placements.updateValue(unit, forKey: row.name) == nil else { throw ProviderIssue.format }
            let status: String
            switch row.status.split(separator: ",").first {
            case "Ready": status = "Ready"
            case "NotReady": status = "Not ready"
            default: status = "Unknown"
            }
            try add(.init(id: unit, name: clean(row.name), role: "kubernetes node", availability: status,
                          services: row.status == status ? nil : [clean("Node status " + row.status)]))
        }
        for row in pods {
            let pod = id("pod", row.uid)
            var services = ["Namespace " + profile.scope]
            if let ready = row.ready { services.append(clean("Ready " + ready)) }
            try add(.init(id: pod, name: clean(row.name), role: "workload", availability: row.status,
                          services: services))
            // Pod.spec.nodeName is the API's explicit placement (Table Node column).
            // This never associates a node with a physical port or other provider.
            if let key = row.node, let node = placements[key] {
                try connect(node, "Node", pod, "Pod", evidence: "logical")
            }
        }
        result.notes.append("Setup verified for namespace " + profile.scope + " · " +
                            String(nodes.count) + " nodes and " + String(pods.count) + " pods.")
        result.notes.append("Ready is the cluster’s report. Placement does not confirm reachability or cabling.")
    }
}

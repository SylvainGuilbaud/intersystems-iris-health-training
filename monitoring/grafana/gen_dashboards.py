#!/usr/bin/env python3
"""Generates the provisioned Grafana dashboards (JSON) of monitoring/grafana/dashboards/.

    python3 monitoring/grafana/gen_dashboards.py

The JSON files are versioned; this script regenerates them after a change (Grafana rereads the folder every 30 s).
  iris-flows.json   application flow tracking: productions, throughput, statuses, queues, errors, HL7 types (training_* metrics)
  iris-system.json  system health of the instances (iris_* metrics)
  iris-logs.json    messages.log of the instances (Loki)
Datasources: Prometheus (uid "prometheus"), Loki (uid "loki"), see provisioning/datasources/.
"""
import json
import os

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "dashboards")
PROM = {"type": "prometheus", "uid": "prometheus"}
LOKI = {"type": "loki", "uid": "loki"}
_id = 0


def _next():
    global _id
    _id += 1
    return _id


def tgt(expr, legend="", ref="A", ds=PROM, instant=False, fmt=None):
    t = {"datasource": ds, "expr": expr, "legendFormat": legend, "refId": ref}
    if instant:
        t.update({"instant": True, "range": False})
    if fmt:
        t["format"] = fmt
    return t


def panel(kind, title, targets, x, y, w, h, unit=None, desc=None, ds=PROM, options=None, defaults=None, overrides=None, transformations=None):
    d = {"unit": unit} if unit else {}
    d.update(defaults or {})
    p = {"id": _next(), "type": kind, "title": title, "datasource": ds, "targets": targets,
         "gridPos": {"x": x, "y": y, "w": w, "h": h},
         "fieldConfig": {"defaults": d, "overrides": overrides or []}, "options": options or {}}
    if desc:
        p["description"] = desc
    if transformations:
        p["transformations"] = transformations
    return p


def row(title, y):
    return {"id": _next(), "type": "row", "title": title, "collapsed": False, "gridPos": {"x": 0, "y": y, "w": 24, "h": 1}, "panels": []}


def steps(*s):
    return {"mode": "absolute", "steps": [{"color": c, "value": v} for c, v in s]}


def stat(title, expr, x, y, w=4, h=4, unit=None, desc=None, th=None, mappings=None, legend="", text="auto"):
    d = {"thresholds": steps(*(th or [("green", None)])), "color": {"mode": "thresholds"}}
    if mappings:
        d["mappings"] = mappings
    return panel("stat", title, [tgt(expr, legend)], x, y, w, h, unit=unit, desc=desc, defaults=d,
                 options={"colorMode": "background", "graphMode": "none", "textMode": text, "justifyMode": "center",
                          "reduceOptions": {"calcs": ["lastNotNull"], "fields": "", "values": False}})


def ts(title, targets, x, y, w=12, h=8, unit=None, desc=None, stack=False, fill=15, ds=PROM, minimum=None, maximum=None):
    d = {"custom": {"drawStyle": "line", "lineWidth": 1, "fillOpacity": fill, "showPoints": "never", "spanNulls": True,
                    "stacking": {"mode": "normal" if stack else "none", "group": "A"}}}
    if minimum is not None:
        d["min"] = minimum
    if maximum is not None:
        d["max"] = maximum
    return panel("timeseries", title, targets, x, y, w, h, unit=unit, desc=desc, ds=ds, defaults=d,
                 options={"legend": {"displayMode": "table", "placement": "bottom", "calcs": ["lastNotNull", "max"]},
                          "tooltip": {"mode": "multi", "sort": "desc"}})


def table(title, expr, x, y, w, h, columns, unit=None, desc=None, sort_by=None):
    """columns: {label_or_Value: display name}; every other label is hidden."""
    rename = {k: v for k, v in columns.items()}
    exclude = {"Time": True, "__name__": True, "job": True, "env": True}
    tr = [{"id": "labelsToFields", "options": {"mode": "columns"}} if False else {"id": "organize", "options": {
        "excludeByName": exclude, "renameByName": rename}}]
    p = panel("table", title, [tgt(expr, instant=True, fmt="table")], x, y, w, h, unit=unit, desc=desc, transformations=tr,
              options={"showHeader": True, "sortBy": [{"displayName": sort_by or "Value", "desc": True}], "footer": {"show": False}})
    return p


def var_query(name, label, query, multi=True):
    return {"name": name, "label": label, "type": "query", "datasource": PROM, "query": {"query": query, "refId": "v"},
            "definition": query, "refresh": 2, "multi": multi, "includeAll": multi, "allValue": ".*" if multi else None,
            "current": {"selected": True, "text": ["All"], "value": ["$__all"]} if multi else {}, "sort": 1}


def dashboard(uid, title, panels, variables, desc="", refresh="30s", tags=None):
    return {"uid": uid, "title": title, "description": desc, "tags": tags or ["iris"], "timezone": "browser", "schemaVersion": 39, "version": 1,
            "editable": True, "graphTooltip": 1, "refresh": refresh, "time": {"from": "now-6h", "to": "now"},
            "templating": {"list": variables}, "annotations": {"list": []}, "panels": panels,
            # navigation bar: one link per dashboard tagged "iris" (current one highlighted), time range and instance kept
            "links": [{"type": "dashboards", "title": "IRIS dashboards", "tags": ["iris"], "asDropdown": False, "includeVars": True,
                       "keepTime": True, "icon": "external link", "targetBlank": False, "tooltip": "", "url": ""}]}


def save(name, d):
    with open(os.path.join(OUT, name), "w") as f:
        json.dump(d, f, indent=1, ensure_ascii=False)
        f.write("\n")


# ---------------------------------------------------------------------------------------------------------------------
# 1. Application flows (training_* metrics, adm.metrics.Collector)
# ---------------------------------------------------------------------------------------------------------------------
F = 'instance=~"$instance",ns=~"$ns"'


def flows():
    p = []
    y = 0
    p.append(row("Overview", y)); y += 1
    state_map = [{"type": "value", "options": {"1": {"text": "Running", "color": "green"}, "2": {"text": "Stopped", "color": "text"},
                                              "3": {"text": "Suspended", "color": "orange"}, "4": {"text": "Troubled", "color": "red"},
                                              "5": {"text": "Net stopped", "color": "red"}}}]
    p.append(stat("Production", f"training_production_state{{{F}}}", 0, y, 8, 5, mappings=state_map, legend="{{instance}} / {{ns}}",
                  th=[("green", None)], desc="State of the production of each interoperability namespace (a stopped production on prod is not necessarily a problem: look at the namespace)."))
    p.append(stat("Messages (5 min)", f"sum(training_flow_messages_recent{{{F}}})", 8, y, 4, 5, th=[("blue", None)], desc="Requests exchanged between components over the last 5 minutes."))
    p.append(stat("Messages (24 h)", f'sum(training_flow_messages_day{{{F}}})', 12, y, 4, 5, th=[("blue", None)]))
    p.append(stat("In error (24 h)", f'sum(training_flow_messages_day{{{F},status=~"error|aborted"}}) or vector(0)', 16, y, 4, 5,
                  th=[("green", None), ("red", 1)], desc="Requests whose status is Error or Aborted."))
    p.append(stat("Queued", f"sum(training_flow_queue_depth{{{F}}}) or vector(0)", 20, y, 4, 5, th=[("green", None), ("orange", 50), ("red", 500)], desc="Messages waiting in the queues of all components."))
    y += 5
    p.append(row("Health of the measures", y)); y += 1
    p.append(stat("Last collection", f"time() - training_metrics_collect_timestamp_seconds{{instance=~\"$instance\"}}", 0, y, 6, 4, unit="s", legend="{{instance}}",
                  th=[("green", None), ("orange", 180), ("red", 600)], desc="Age of the measures: the scheduled task runs every minute. Red = task stopped."))
    p.append(stat("Collection duration", f"training_metrics_collect_seconds{{instance=~\"$instance\"}}", 6, y, 6, 4, unit="s", legend="{{instance}}",
                  th=[("green", None), ("orange", 10), ("red", 30)]))
    p.append(stat("Collection errors", f'sum by (instance) (training_metrics_errors{{instance=~"$instance"}}) or vector(0)', 12, y, 6, 4, legend="{{instance}}",
                  th=[("green", None), ("orange", 1)], desc="Number of measure blocks that failed (label id and ns in the metric training_metrics_errors)."))
    p.append(stat("Metrics endpoint", 'up{job="iris",instance=~"$instance"}', 18, y, 6, 4, legend="{{instance}}", th=[("red", None), ("green", 1)],
                  mappings=[{"type": "value", "options": {"0": {"text": "DOWN"}, "1": {"text": "UP"}}}]))
    y += 4
    p.append(row("Throughput", y)); y += 1
    p.append(ts("Messages per 5 minutes, by target", [tgt(f"sum by (instance, ns, target) (training_flow_messages_recent{{{F}}})", "{{instance}} · {{ns}} → {{target}}")],
                0, y, 12, 8, desc="Requests created in the last 5 minutes (sliding window, refreshed every minute) by receiving component.", stack=True))
    p.append(ts("Messages over 24 h, by status", [tgt(f"sum by (instance, status) (training_flow_messages_day{{{F}}})", "{{instance}} · {{status}}")],
                12, y, 12, 8, desc="Sliding 24 h window: a step down means old messages left the window (or were purged).", stack=True))
    y += 8
    p.append(ts("Processing time", [tgt(f"max by (instance, ns, target) (training_flow_processing_seconds_avg{{{F}}})", "avg · {{instance}} · {{ns}} → {{target}}", "A"),
                                    tgt(f"max by (instance, ns, target) (training_flow_processing_seconds_max{{{F}}})", "max · {{instance}} · {{ns}} → {{target}}", "B")],
                0, y, 12, 8, unit="s", desc="Time between the creation of a request and the end of its processing (requests of the last 5 minutes)."))
    p.append(ts("Queue depth", [tgt(f"max by (instance, ns, queue) (training_flow_queue_depth{{{F}}} > 0)", "{{instance}} · {{ns}} · {{queue}}")],
                12, y, 12, 8, desc="Only the queues that are not empty are drawn. A queue that keeps growing means a blocked or too slow component."))
    y += 8
    p.append(row("Freshness and errors", y)); y += 1
    p.append(table("Time since the last message, by component",
                   f"time() - training_flow_last_message_timestamp_seconds{{{F}}}", 0, y, 12, 9,
                   {"instance": "Instance", "ns": "Namespace", "target": "Component", "Value": "Age (s)"}, unit="s", sort_by="Age (s)",
                   desc="Age of the last request received by each component over the last 24 h. A component absent from the list received nothing in 24 h."))
    p.append(table("Not delivered messages (24 h)",
                   f'sum by (instance, ns, source, target, status) (training_flow_messages_day{{{F},status!~"completed|delivered|discarded"}})', 12, y, 12, 9,
                   {"instance": "Instance", "ns": "Namespace", "source": "From", "target": "To", "status": "Status", "Value": "Messages"},
                   sort_by="Messages", desc="Every status except completed, delivered and discarded: errors, suspended, queued, deferred, aborted."))
    y += 9
    p.append(ts("Event Log errors and warnings per hour", [tgt(f"sum by (instance, ns, config, level) (training_flow_log_events_hour{{{F}}})", "{{instance}} · {{ns}} · {{config}} · {{level}}")],
                0, y, 24, 7, desc="Entries of the Event Log (Error, Warning, Alert) over the last hour, by component.", stack=True))
    y += 7
    p.append(row("HL7", y)); y += 1
    p.append(panel("barchart", "HL7 messages by structure (24 h)",
                   [tgt(f"sum by (type) (training_hl_messages_day{{{F}}})", "{{type}}", instant=True, fmt="table")], 0, y, 10, 9,
                   desc="Requests carrying an HL7 message, counted at every hop of the flow (ADT_A01, ORU_R01...).",
                   options={"orientation": "horizontal", "xField": "type", "legend": {"showLegend": False}, "showValue": "auto"},
                   transformations=[{"id": "organize", "options": {"excludeByName": {"Time": True}}}]))
    p.append(table("HL7 messages by source and structure (24 h)",
                   f"sum by (instance, ns, source, type) (training_hl_messages_day{{{F}}})", 10, y, 14, 9,
                   {"instance": "Instance", "ns": "Namespace", "source": "From", "type": "Structure", "Value": "Messages"}, sort_by="Messages"))
    y += 9
    return dashboard("iris-flows", "IRIS · Flow tracking", p, [
        var_query("instance", "Instance", "label_values(training_production_state, instance)"),
        var_query("ns", "Namespace", 'label_values(training_production_state{instance=~"$instance"}, ns)')],
        desc="Application flows of the interoperability productions (metrics training_*, collected every minute by adm.metrics.Collector).")


# ---------------------------------------------------------------------------------------------------------------------
# 2. System
# ---------------------------------------------------------------------------------------------------------------------
def system():
    p = []
    y = 0
    I = 'instance=~"$instance"'
    p.append(row("State", y)); y += 1
    p.append(stat("System state", f"iris_system_state{{{I}}}", 0, y, 4, 4, legend="{{instance}}", th=[("green", None), ("orange", 1), ("red", 2)],
                  mappings=[{"type": "value", "options": {"0": {"text": "OK"}, "1": {"text": "Warning"}, "2": {"text": "Alert"}}}]))
    p.append(stat("Alerts", f"iris_system_alerts_new{{{I}}}", 4, y, 4, 4, legend="{{instance}}", th=[("green", None), ("red", 1)], desc="New alerts in alerts.log."))
    p.append(stat("CPU", f"iris_cpu_usage{{{I}}}", 8, y, 4, 4, unit="percent", legend="{{instance}}", th=[("green", None), ("orange", 70), ("red", 90)]))
    p.append(stat("Memory", f"iris_phys_mem_percent_used{{{I}}}", 12, y, 4, 4, unit="percent", legend="{{instance}}", th=[("green", None), ("orange", 85), ("red", 95)]))
    p.append(stat("Journal free space", f"iris_jrn_free_space{{{I}}}", 16, y, 4, 4, unit="mbytes", legend="{{instance}}", th=[("red", None), ("orange", 2000), ("green", 5000)]))
    p.append(stat("License used", f"iris_license_percent_used{{{I}}}", 20, y, 4, 4, unit="percent", legend="{{instance}}", th=[("green", None), ("orange", 80), ("red", 95)]))
    y += 4
    p.append(row("Activity", y)); y += 1
    p.append(ts("CPU", [tgt(f"iris_cpu_usage{{{I}}}", "{{instance}}")], 0, y, 8, 7, unit="percent", minimum=0, maximum=100))
    p.append(ts("Global references / s", [tgt(f"iris_glo_ref_per_sec{{{I}}}", "refs · {{instance}}", "A"), tgt(f"iris_glo_update_per_sec{{{I}}}", "updates · {{instance}}", "B")], 8, y, 8, 7))
    p.append(ts("Physical reads and writes / s", [tgt(f"iris_phys_reads_per_sec{{{I}}}", "reads · {{instance}}", "A"), tgt(f"iris_phys_writes_per_sec{{{I}}}", "writes · {{instance}}", "B")], 16, y, 8, 7))
    y += 7
    p.append(ts("Web sessions and gateway latency", [tgt(f"iris_csp_sessions{{{I}}}", "sessions · {{instance}}", "A"), tgt(f"iris_csp_gateway_latency{{{I}}}", "latency (ms) · {{instance}}", "B")], 0, y, 8, 7))
    p.append(ts("SQL queries / s", [tgt(f"iris_sql_queries_per_second{{{I}}}", "{{instance}}")], 8, y, 8, 7))
    p.append(ts("Journal writes / s", [tgt(f"iris_jrn_entry_per_sec{{{I}}}", "{{instance}}")], 16, y, 8, 7))
    y += 7
    p.append(row("Storage", y)); y += 1
    p.append(ts("Databases: free space", [tgt(f"topk(10, iris_db_free_space{{{I}}})", "{{instance}} · {{id}}")], 0, y, 12, 8, unit="mbytes"))
    p.append(ts("Disks: percent used", [tgt(f"iris_disk_percent_full{{{I}}}", "{{instance}} · {{id}}")], 12, y, 12, 8, unit="percent", minimum=0, maximum=100))
    return dashboard("iris-system", "IRIS · System", p, [var_query("instance", "Instance", "label_values(iris_system_state, instance)")],
                     desc="System health of the IRIS instances (iris_* metrics of the system monitor).")


# ---------------------------------------------------------------------------------------------------------------------
# 3. Logs
# ---------------------------------------------------------------------------------------------------------------------
def logs():
    p = []
    S = '{job="iris", instance=~"$instance", level=~"$level"}'
    p.append(ts("Messages by severity", [tgt('sum by (level) (count_over_time({job="iris", instance=~"$instance"} [$__interval]))', "{{level}}", ds=LOKI)],
                0, 0, 24, 7, ds=LOKI, stack=True, fill=40,
                desc="Severity of messages.log: info 0, warning 1, severe 2, fatal 3."))
    p[-1]["fieldConfig"]["overrides"] = [
        {"matcher": {"id": "byName", "options": n}, "properties": [{"id": "color", "value": {"mode": "fixed", "fixedColor": c}}]}
        for n, c in [("info", "blue"), ("warning", "orange"), ("severe", "red"), ("fatal", "dark-red")]]
    p.append(panel("logs", "messages.log", [tgt(f'{S} |~ "(?i).*$search.*"', ds=LOKI)], 0, 7, 24, 18, ds=LOKI,
                   options={"showTime": True, "wrapLogMessage": True, "enableLogDetails": True, "sortOrder": "Descending", "dedupStrategy": "none"}))
    lv = {"name": "level", "label": "Severity", "type": "custom", "multi": True, "includeAll": True, "allValue": ".+",
          "query": "info,warning,severe,fatal", "current": {"selected": True, "text": ["All"], "value": ["$__all"]}}
    se = {"name": "search", "label": "Search", "type": "textbox", "query": "", "current": {"text": "", "value": ""}}
    inst = {"name": "instance", "label": "Instance", "type": "query", "datasource": LOKI, "query": {"label": "instance", "refId": "v", "stream": "", "type": 1},
            "definition": "instance", "refresh": 2, "multi": True, "includeAll": True, "allValue": ".*", "current": {"selected": True, "text": ["All"], "value": ["$__all"]}}
    return dashboard("iris-logs", "IRIS · Logs", p, [inst, lv, se], desc="messages.log of the IRIS instances, collected by Alloy (Loki).")


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    save("iris-flows.json", flows())
    save("iris-system.json", system())
    save("iris-logs.json", logs())
    print("dashboards written in", OUT)

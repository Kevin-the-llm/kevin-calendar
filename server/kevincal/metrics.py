"""Every Prometheus metric the service exports, and the numbers behind them.

Dashboards and alerts are written against these names. Labels are short codes
such as route templates, never ids, titles or addresses.
"""

import threading

# Seconds, from a quick API call to Kevin's slowest answer.
HISTOGRAM_BUCKETS = (0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5, 10, 30, 60, 120)

# name: (type, label names, help)
METRICS = {
    "kevincal_http_requests_total": (
        "counter", ("route", "code"), "API requests by route template and status code."),
    "kevincal_http_request_seconds": (
        "histogram", ("route",), "API latency by route template."),
    "kevincal_client_pq_total": (
        "counter", ("post_quantum",),
        "API requests by whether the client's TLS group was post-quantum."),
    "kevincal_feed_reads_total": (
        "counter", ("result",), "Tries to read a subscription: ok, or the kind of problem."),
    "kevincal_kevin_requests_total": (
        "counter", ("feature", "result"), "Questions to Kevin: ok, or busy for any failure."),
    "kevincal_kevin_request_seconds": (
        "histogram", ("feature",), "How long people wait for Kevin."),
    "kevincal_debug_reports_total": (
        "counter", ("reason",), "Logs that the app sent: manual, or after a crash."),
    "kevincal_store_bytes": (
        "gauge", (), "Size of the store on disk."),
}


class Histogram:
    """Counts of one series: per bucket, in total, and their sum."""

    def __init__(self):
        self.bucket_counts = [0] * len(HISTOGRAM_BUCKETS)
        self.sum = 0.0
        self.count = 0

    def add(self, value):
        """Counts one value. Prometheus buckets also hold all smaller values."""
        for index, upper_edge in enumerate(HISTOGRAM_BUCKETS):
            if value <= upper_edge:
                self.bucket_counts[index] += 1
        self.sum += value
        self.count += 1


class Registry:
    """The current numbers. A name that is not in METRICS raises an error."""

    def __init__(self):
        self._lock = threading.Lock()
        self._series = {}
        for name in METRICS:
            self._series[name] = {}

    def _label_values(self, name, wanted_type, labels):
        """Checks the labels, and returns their values in the declared order."""
        metric_type, label_names, _help = METRICS[name]
        if metric_type != wanted_type:
            raise TypeError(f"{name} is a {metric_type}, not a {wanted_type}")
        if set(labels) != set(label_names):
            raise ValueError(f"{name} takes the labels {label_names}")
        return tuple(str(labels[label_name]) for label_name in label_names)

    def increase(self, name, amount=1, **labels):
        """Adds to a counter. An amount of 0 makes the series show up."""
        label_values = self._label_values(name, "counter", labels)
        with self._lock:
            series = self._series[name]
            series[label_values] = series.get(label_values, 0) + amount

    def set(self, name, value, **labels):
        """Sets a gauge."""
        label_values = self._label_values(name, "gauge", labels)
        with self._lock:
            self._series[name][label_values] = value

    def observe(self, name, value, **labels):
        """Counts a value in a histogram."""
        label_values = self._label_values(name, "histogram", labels)
        with self._lock:
            histogram = self._series[name].setdefault(label_values, Histogram())
            histogram.add(value)

    def text(self):
        """Returns everything in the Prometheus text format."""
        lines = []
        with self._lock:
            for name, (metric_type, label_names, help_text) in METRICS.items():
                lines.append(f"# HELP {name} {help_text}")
                lines.append(f"# TYPE {name} {metric_type}")
                for label_values, value in sorted(self._series[name].items()):
                    labels = dict(zip(label_names, label_values))
                    if metric_type == "histogram":
                        lines.extend(_histogram_lines(name, labels, value))
                    else:
                        lines.append(_line(name, labels, value))
        return "\n".join(lines) + "\n"


def _histogram_lines(name, labels, histogram):
    """Returns the lines of one histogram series."""
    lines = []
    for upper_edge, count in zip(HISTOGRAM_BUCKETS, histogram.bucket_counts):
        lines.append(_line(name + "_bucket", {**labels, "le": upper_edge}, count))
    lines.append(_line(name + "_bucket", {**labels, "le": "+Inf"}, histogram.count))
    lines.append(_line(name + "_sum", labels, histogram.sum))
    lines.append(_line(name + "_count", labels, histogram.count))
    return lines


def _line(name, labels, value):
    """Returns one sample line."""
    if not labels:
        return f"{name} {value}"
    pairs = ",".join(f'{label_name}="{label_value}"' for label_name, label_value in labels.items())
    return f"{name}{{{pairs}}} {value}"

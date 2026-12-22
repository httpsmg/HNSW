import csv
import sys
from collections import defaultdict
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

CSV_PATH = sys.argv[1] if len(sys.argv) > 1 else "results_new.csv"
COLORS = ["#0072B2", "#D55E00", "#009E73", "#CC79A7", "#E69F00", "#56B4E9"]
MARKERS = ["o", "s", "^", "D", "v", "P"]
METRIC_LABEL = {
    "l2": "L2 (<->)",
    "cosine": "cosine (<=>)",
    "ip": "inner product (<#>)",
    "l1": "L1 (<+>)",
}

def load(path):
    rows = []
    with open(path, newline="", encoding="utf-8") as f:
        for r in csv.DictReader(f):
            rows.append(
                {
                    "exp": r["exp"],
                    "metric": r["metric"],
                    "cfg": r["cfg"],
                    "param": int(r["param"]),
                    "recall": float(r["recall"]),
                    "p50": float(r["p50_ms"]),
                    "p95": float(r["p95_ms"]),
                    "qps": float(r["qps"]),
                }
            )
    return rows

def series(rows, **flt):
    pts = [r for r in rows if all(r[k] == v for k, v in flt.items())]
    return sorted(pts, key=lambda r: r["param"])

def style(ax, xlabel, ylabel, title):
    ax.set_xlabel(xlabel)
    ax.set_ylabel(ylabel)
    ax.set_title(title, fontsize=11)
    ax.grid(True, alpha=0.3)

def exact_latency(rows, metric):
    pts = series(rows, exp="A_metric", metric=metric, cfg="exact")
    return pts[0]["p50"] if pts else None

def fig1_recall_vs_ef(rows):
    fig, ax = plt.subplots(figsize=(7, 4.5))
    for i, m in enumerate(["l2", "cosine", "ip", "l1"]):
        pts = series(rows, exp="A_metric", metric=m, cfg="hnsw_m16_efc64")
        if not pts:
            continue
        ax.plot([p["param"] for p in pts], [p["recall"] for p in pts],
                marker=MARKERS[i], color=COLORS[i], label=METRIC_LABEL[m])
    ax.set_xscale("log", base=2)
    style(ax, "hnsw.ef_search", "recall@10",
          "Recall от ef_search для разных метрик (HNSW, m=16, ef_construction=64)")
    ax.legend()
    fig.tight_layout()
    fig.savefig("./plots/fig1.png", dpi=150)
    plt.close(fig)

def fig2_tradeoff_metrics(rows):
    fig, axes = plt.subplots(1, 2, figsize=(12, 4.5), sharey=True)
    for ax, key, name in zip(axes, ["p50", "p95"], ["p50", "p95"]):
        for i, m in enumerate(["l2", "cosine", "ip", "l1"]):
            pts = series(rows, exp="A_metric", metric=m, cfg="hnsw_m16_efc64")
            if not pts:
                continue

            ax.plot([p[key] for p in pts], [p["recall"] for p in pts],
                    marker=MARKERS[i], color=COLORS[i], label=METRIC_LABEL[m])

            if m == "ip":
                endpoint_pts = [pts[0], pts[-1]]
                for p, label, offset in zip(
                    endpoint_pts,
                    ["10", "320"],
                    [(5, -14), (5, -14)],
                ):
                    ax.annotate(
                        label,
                        (p[key], p["recall"]),
                        textcoords="offset points",
                        xytext=offset,
                        fontsize=7,
                        ha="left",
                        va="top",
                        bbox={"boxstyle": "round,pad=0.15", "fc": "white", "ec": "none", "alpha": 0.8},
                    )
            else:
                for p in pts:
                    ax.annotate(str(p["param"]), (p[key], p["recall"]),
                                textcoords="offset points", xytext=(3, -9), fontsize=7)

        ax.set_xscale("log")
        style(ax, f"задержка {name}, мс", "recall@10",
              f"Кривая точность-скорость ({name}); подписи - ef_search")
    axes[0].legend(loc="lower right")
    fig.tight_layout()
    fig.savefig("./plots/fig2.png", dpi=150)
    plt.close(fig)

def fig3_index_params(rows):
    fig, ax = plt.subplots(figsize=(7.5, 4.8))
    cfgs = ["hnsw_m8_efc64", "hnsw_m16_efc64", "hnsw_m16_efc200",
            "hnsw_m32_efc64", "hnsw_m32_efc200"]
    for i, c in enumerate(cfgs):
        pts = (series(rows, exp="A_metric", metric="l2", cfg=c)
               + series(rows, exp="B_params", metric="l2", cfg=c))
        pts.sort(key=lambda r: r["param"])
        if not pts:
            continue
        ax.plot([p["p50"] for p in pts], [p["recall"] for p in pts],
                marker=MARKERS[i], color=COLORS[i],
                label=c.replace("hnsw_", "").replace("_", ", ef_c=").replace("efc", ""))
    ax.set_xscale("log")
    style(ax, "задержка p50, мс", "recall@10",
          "Влияние параметров индекса HNSW (метрика L2, точки - ef_search 10..320)")
    ax.legend(title="m, ef_construction")
    fig.tight_layout()
    fig.savefig("./plots/fig3.png", dpi=150)
    plt.close(fig)

def fig4_hnsw_vs_ivf(rows):
    fig, ax = plt.subplots(figsize=(7.5, 4.8))
    h = series(rows, exp="A_metric", metric="l2", cfg="hnsw_m16_efc64")
    if h:
        ax.plot([p["p50"] for p in h], [p["recall"] for p in h], marker="o",
                color=COLORS[0], label="HNSW m=16, ef_c=64 (ef_search 10..320)")
    ivf = [r for r in rows if r["exp"] == "C_ivf"]
    ivf.sort(key=lambda r: r["param"])
    if ivf:
        ax.plot([p["p50"] for p in ivf], [p["recall"] for p in ivf], marker="s",
                color=COLORS[1], label="IVFFlat (probes 1..80)")
        for p in ivf:
            ax.annotate(str(p["param"]), (p["p50"], p["recall"]),
                        textcoords="offset points", xytext=(3, -9), fontsize=7)
    ex = exact_latency(rows, "l2")
    if ex is not None:
        ax.scatter([ex], [1.0], marker="*", s=160, color="black", zorder=5,
                   label="точный перебор (seq scan)")
    ax.set_xscale("log")
    style(ax, "задержка p50, мс", "recall@10",
          "HNSW против IVFFlat и точного перебора (L2)")
    ax.legend(loc="lower right")
    fig.tight_layout()
    fig.savefig("./plots/fig4.png", dpi=150)
    plt.close(fig)

def main():
    rows = load(CSV_PATH)
    if not rows:
        sys.exit("results.csv пуст")
    fig1_recall_vs_ef(rows)
    fig2_tradeoff_metrics(rows)
    fig3_index_params(rows)
    fig4_hnsw_vs_ivf(rows)

if __name__ == "__main__":
    main()

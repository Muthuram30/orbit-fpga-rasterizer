"""Plot the measured XSim datapath trace. Requires Matplotlib."""

import argparse
import csv

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt


INK = "#17253a"
MUTED = "#475972"
ACCENT = "#145a96"
GRID = "#dce4ed"


def integer(row, key):
    return int(row[key])


def mask(row, key):
    return f"0x{integer(row, key):x}"


def first_quad_run(rows):
    return [row for row in rows if row["event"] == "walk" and row["draw"] == "1"][:4]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("trace")
    parser.add_argument("output")
    args = parser.parse_args()
    with open(args.trace, newline="") as source:
        rows = list(csv.DictReader(source))

    setup = next(row for row in rows if row["event"] == "setup")
    quads = first_quad_run(rows)
    compares = [row for row in rows if row["event"] == "compare" and row["address"] == "0"]

    plt.rcParams.update({"text.color": INK, "axes.labelcolor": INK,
                         "xtick.color": MUTED, "ytick.color": MUTED})
    fig = plt.figure(figsize=(8.2, 5.65), facecolor="white")
    fig.text(0.08, 0.95, "Orbit datapath experiment", size=20, weight="bold")
    fig.text(0.08, 0.902, "AMD Vivado XSim 2025.1  |  16 × 8 framebuffer  |  Two overlapping draws",
             size=10, color=MUTED)

    fig.text(0.08, 0.836, "1   Triangle setup", size=12, weight="bold")
    a, b, seed = (integer(setup, key) for key in ("product_a", "product_b", "seed"))
    fig.text(0.08, 0.785, f"{a} − ({b}) = {seed}".replace("-", "−"), size=14, color=ACCENT)
    fig.text(0.47, 0.788, f"Signed double area   {integer(setup, 'area')}", size=10)
    fig.text(0.08, 0.748, "Diagonal edge seed from two signed products, before top-left bias",
             size=9, color=MUTED)

    fig.text(0.08, 0.683, "2   Four-lane edge walker", size=12, weight="bold")
    ax = fig.add_axes((0.12, 0.398, 0.77, 0.215))
    positions = range(len(quads))
    values = [integer(row, "edge") for row in quads]
    ax.plot(positions[:3], values[:3], "o-", color=ACCENT, lw=2, zorder=3)
    ax.plot(positions[3], values[3], "o", color=ACCENT, zorder=3)
    for index, value in enumerate(values):
        ax.annotate(str(value), (index, value), xytext=(0, 9), textcoords="offset points",
                    ha="center", size=10, color=ACCENT)
    ax.annotate(f"Quad increment  {integer(setup, 'quad_step')}".replace("-", "−"),
                (1, values[1]), xytext=(10, 9), textcoords="offset points", size=9, color=MUTED)
    ax.annotate(f"Row restart  {values[0]} − {abs(integer(setup, 'row_step'))}",
                (3, values[3]), xytext=(-10, -20), textcoords="offset points",
                ha="right", size=9, color=MUTED)
    ax.axvline(2.5, color=GRID, lw=1.1, ls="--")
    ax.set_xlim(-0.35, 3.35)
    ax.set_ylim(0, 155)
    ax.set_xticks(list(positions), [f"{row['address']}  /  {mask(row, 'coverage')}" for row in quads])
    ax.set_yticks([0, 50, 100, 150])
    ax.set_ylabel("Lane 0 edge", size=9)
    ax.set_xlabel("Quad address / 4-bit coverage mask", size=9)
    ax.grid(axis="y", color=GRID)
    ax.set_axisbelow(True)
    for spine in ax.spines.values():
        spine.set_visible(False)
    ax.tick_params(length=0, labelsize=9)

    fig.text(0.08, 0.274, "3   Depth compare and BRAM write", size=12, weight="bold")
    table = fig.add_axes((0.08, 0.05, 0.84, 0.183))
    table.set_axis_off()
    columns = ["Draw at quad 0", "Incoming Z", "Stored Z", "Coverage", "Write mask"]
    data = [[f"Draw {row['draw']}", f"{integer(row, 'incoming_depth'):,}",
             f"{integer(row, 'stored_depth'):,}", mask(row, "compare_coverage"),
             mask(row, "write_mask")] for row in compares]
    cells = table.table(cellText=data, colLabels=columns, cellLoc="center", colLoc="center",
                        colWidths=[0.24, 0.19, 0.19, 0.19, 0.19], bbox=[0, 0, 1, 1])
    cells.auto_set_font_size(False)
    cells.set_fontsize(10)
    for (row, column), cell in cells.get_celld().items():
        cell.set_edgecolor("white")
        cell.set_facecolor("#e8f0f8" if row == 0 else "#f3f6f9")
        if row == 0 or column == 4:
            cell.set_text_props(weight="bold", color=INK)
    fig.savefig(args.output, dpi=160, metadata={"Title": "Orbit XSim datapath experiment"})


if __name__ == "__main__":
    main()

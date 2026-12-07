# Two summary figures for the paper, from committed CSVs (never solves or simulates anything):
#
#   final_mse_<noise>.pdf        Per-channel MSE versus N of the A-optimal design and the naive baseline, one panel per family,
#                                one color per theta range. Baseline: bypass unicast (one crossing of each channel, uniform
#                                weights) for bit flip with the Hadamard shield; out-and-back (uniform) for depolarizing.
#                                Source: results/v0.5.1_audit/exp5_gain.csv (Exp 5 with the two-start estimator of v0.5.1).
#   final_probes_vs_weights_<noise>.pdf
#                                Mean A value (tr F_θ⁻¹ per probe) at N nearest 16, per family and theta range, for
#                                naive probes with optimal weights, optimal probes with uniform weights, and the optimal design.
#                                Sources: results/exp5_gain.csv (optimal, opt_support_uniform) and results/probes_vs_weights.csv.
#
#   julia --project=experiments experiments/plot_final.jl

using Statistics
using CSV
using DataFrames
using CairoMakie
include(joinpath(@__DIR__, "plot_scaling.jl"))     # common.jl, plot_style.jl, FAMILY_TITLES, _xaxis, _GRID_SIZE

const FINAL_RANGES = (("0.05-0.3", L"\theta_i \in [0.05, 0.3]", COLOR_BITFLIP),
                      ("0.005-0.03", L"\theta_i \in [0.005, 0.03]", COLOR_AQUA),
                      ("0.0005-0.003", L"\theta_i \in [0.0005, 0.003]", COLOR_DEPOL))
const FINAL_NAIVE = Dict("BitFlip" => ("single_pass", "Bypass unicast"), "Depolarizing" => ("seed_uniform", "Out-and-back"))
const FINAL_OK = ("optimal", "optimal_inaccurate", "closed_form", "manual")   # as paper_numbers.jl (PN_OK); timeouts are dropped
const FAMILY_SHORT = Dict(:star => "Star", :dumbbell => "Dumbbell", :random_sparse => "Rand. sparse",
                          :random_dense => "Rand. dense", :tree => "Tree", :path => "Path")

# Mean per-channel MSE over the draws where both the optimal and the naive design have a result.
function final_mse_table(df::DataFrame, noise::AbstractString)
    naive = FINAL_NAIVE[noise][1]
    d = df[(df.noise .== noise) .& (df.status .∈ Ref(FINAL_OK)) .& isfinite.(df.mse_total), :]
    k = [:family, :N, :r, :theta_range]
    opt = rename(d[d.design .== "optimal", vcat(k, [:mse_total, :crb_a])], :mse_total => :mse_opt, :crb_a => :crb_opt)
    nv = rename(d[d.design .== naive, vcat(k, [:mse_total, :crb_a])], :mse_total => :mse_naive, :crb_a => :crb_naive)
    j = innerjoin(opt, nv; on = k)
    return combine(groupby(j, [:family, :N, :theta_range]),
                   [:mse_opt, :N] => ((m, n) -> mean(m ./ n)) => :mse_opt, [:mse_naive, :N] => ((m, n) -> mean(m ./ n)) => :mse_naive,
                   [:crb_opt, :N] => ((m, n) -> mean(m ./ n)) => :crb_opt, nrow => :draws)
end

# `common_range = true`: in each panel, cut every theta-range line at the smallest of the lines' largest N, so all lines
# cover the same N (used for depolarizing, whose low-noise lines stop where a design solve timed out).
function plot_final_mse(df::DataFrame, noise::AbstractString; save_path = nothing, common_range::Bool = false)
    t = final_mse_table(df, noise)
    naive_label = FINAL_NAIVE[noise][2]
    fig = Figure(size = _GRID_SIZE)
    for (i, family) in enumerate(FAMILIES)
        row, col = divrem(i - 1, 3) .+ (1, 1)
        d = t[t.family .== String(family), :]
        if common_range && !isempty(d)
            Nmax = minimum(maximum(g.N) for g in groupby(d, :theta_range))
            d = d[d.N .<= Nmax, :]
        end
        ax = Axis(fig[row, col]; xlabel = L"N", ylabel = "MSE per channel", yscale = log10, title = FAMILY_TITLES[family],
                  _xaxis(family, isempty(d) ? [2, 64] : d.N)...)
        outer_labels!(ax, row, col, 2)
        plotted = Float64[]
        for (tag, _, color) in FINAL_RANGES
            s = sort(d[d.theta_range .== tag, :], :N)
            isempty(s) && continue
            lines!(ax, s.N, s.mse_naive; color, linestyle = :dash)
            scatter!(ax, s.N, s.mse_naive; color, marker = :rect, markersize = 3.5)
            lines!(ax, s.N, s.mse_opt; color)
            scatter!(ax, s.N, s.mse_opt; color, marker = :circle, markersize = 3.5)
            append!(plotted, s.mse_naive, s.mse_opt)
        end
        isempty(plotted) || (ax.yticks = log_ticks(plotted))
    end
    entries = Any[[LineElement(color = c, linewidth = 1.2)] for (_, _, c) in FINAL_RANGES]
    labels = Any[l for (_, l, _) in FINAL_RANGES]
    push!(entries, [LineElement(color = COLOR_REF), MarkerElement(color = COLOR_REF, marker = :circle, markersize = 3.5)])
    push!(labels, "Optimal")
    push!(entries, [LineElement(color = COLOR_REF, linestyle = :dash), MarkerElement(color = COLOR_REF, marker = :rect, markersize = 3.5)])
    push!(labels, naive_label * ", uniform")
    Legend(fig[3, 1:3], entries, labels; orientation = :horizontal, nbanks = 1, tellheight = true, tellwidth = false)
    save_paper_figure(fig, save_path)
    return fig
end

# Mean A value over the draws at the grid point nearest N = 16 (per family, noise and theta range, among the N where all
# three designs exist), for the three bars.
function probes_vs_weights_table(exp5::DataFrame, pvw::DataFrame)
    e = exp5[(exp5.status .∈ Ref(FINAL_OK)) .& isfinite.(exp5.value), :]
    k = [:family, :N, :r, :noise, :theta_range]
    opt = rename(e[e.design .== "optimal", vcat(k, [:value])], :value => :optimal)
    su = rename(e[e.design .== "opt_support_uniform", vcat(k, [:value])], :value => :opt_probes_uniform)
    ow = rename(pvw[:, vcat(k, [:value])], :value => :naive_probes_optimal)
    j = innerjoin(opt, su, ow; on = k)
    out = NamedTuple[]
    for g in groupby(j, [:family, :noise, :theta_range])
        Ns = unique(g.N); N16 = Ns[argmin(abs.(Ns .- 16))]
        s = g[g.N .== N16, :]
        push!(out, (family = first(g.family), noise = first(g.noise), theta_range = first(g.theta_range), N = N16, draws = nrow(s),
                    naive_probes_optimal = mean(s.naive_probes_optimal), opt_probes_uniform = mean(s.opt_probes_uniform),
                    optimal = mean(s.optimal)))
    end
    return DataFrame(out)
end

_factor(x) = x >= 10 ? string("×", round(Int, x)) : string("×", round(x, digits = 1))

# Bars per family at the grid point nearest N = 16 (N = 15 for the path, 17 for the dumbbell); a family marked * is at a smaller
# N because its line stopped there (the optimal design timed out at the next grid point).
function plot_probes_vs_weights(t::DataFrame, noise::AbstractString; save_path = nothing)
    naive_label = FINAL_NAIVE[noise][2]
    bars = (("naive_probes_optimal", naive_label * " probes, optimal weights", "#b9b7ae"),
            ("opt_probes_uniform", "Optimal probes, uniform weights", COLOR_AQUA),
            ("optimal", "Optimal probes and weights", noise == "BitFlip" ? COLOR_BITFLIP : COLOR_DEPOL))
    fig = Figure(size = (PAPER_WIDTH, 190))
    for (c, (tag, title, _)) in enumerate(FINAL_RANGES)
        d = t[(t.noise .== noise) .& (t.theta_range .== tag), :]
        fams = [f for f in FAMILIES if String(f) in d.family]
        xs = Int[]; ys = Float64[]; grp = Int[]; cols = Any[]
        for (i, f) in enumerate(fams), (b, (col, _, color)) in enumerate(bars)
            push!(xs, i); push!(ys, d[d.family .== String(f), col][1]); push!(grp, b); push!(cols, color)
        end
        lo = 10.0^floor(log10(minimum(ys)) - 0.3)
        ax = Axis(fig[1, c]; title, ylabel = L"A \textrm{ value } \; \mathrm{tr}\,F_\theta^{-1} \textrm{ per probe}", yscale = log10,
                  xticks = (1:length(fams), [FAMILY_SHORT[f] * (abs(d[d.family .== String(f), :N][1] - 16) > 1 ? "*" : "") for f in fams]),
                  xticklabelrotation = π / 4)
        c == 1 || (ax.ylabelvisible = false)
        barplot!(ax, xs, ys; dodge = grp, color = cols, fillto = lo, gap = 0.25, dodge_gap = 0.05)
        ylims!(ax, lo, nothing)
        ax.yticks = log_ticks(vcat(ys, lo))
        # the factor over the optimum above each naive-probe bar
        for (i, f) in enumerate(fams)
            r = d[d.family .== String(f), :]
            text!(ax, i - 0.28, r.naive_probes_optimal[1]; text = _factor(r.naive_probes_optimal[1] / r.optimal[1]),
                  align = (:center, :bottom), fontsize = 5, color = COLOR_REF)
        end
    end
    Legend(fig[2, 1:3], [PolyElement(color = color) for (_, _, color) in bars], Any[l for (_, l, _) in bars];
           orientation = :horizontal, tellheight = true, tellwidth = false)
    save_paper_figure(fig, save_path)
    return fig
end

function plot_final(dir = joinpath(@__DIR__, "results"))
    mse_df = CSV.read(joinpath(dir, "v0.5.1_audit", "exp5_gain.csv"), DataFrame)
    for (noise, tag) in (("BitFlip", "bitflip"), ("Depolarizing", "depol"))
        plot_final_mse(mse_df, noise; save_path = joinpath(dir, "final_mse_$tag.png"), common_range = noise == "Depolarizing")
    end
    t = probes_vs_weights_table(CSV.read(joinpath(dir, "exp5_gain.csv"), DataFrame), CSV.read(joinpath(dir, "probes_vs_weights.csv"), DataFrame))
    CSV.write(joinpath(dir, "probes_vs_weights_summary.csv"), t)
    for (noise, tag) in (("BitFlip", "bitflip"), ("Depolarizing", "depol"))
        plot_probes_vs_weights(t, noise; save_path = joinpath(dir, "final_probes_vs_weights_$tag.png"))
    end
    return nothing
end

if abspath(PROGRAM_FILE) == @__FILE__
    plot_final()
end

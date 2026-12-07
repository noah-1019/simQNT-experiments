# Probes versus weights: which matters more, choosing the right probes or weighting them optimally?
# For every Exp 5 cell (same graphs, theta and noise ranges), adds the A value of the NAIVE probe set with OPTIMAL weights:
#   bit flip, Hadamard shield:  the bypass-unicast probes (one crossing of each channel, X = I)
#   depolarizing, Euler:        the out-and-back probes (out_and_back_seed)
# The other two bars of the comparison are already in exp5_gain.csv: the optimal probes with uniform weights
# (`opt_support_uniform`) and the optimal design (`optimal`). Both naive probe sets have exactly N linearly independent rows,
# so the A-optimal weights are found exactly by the multiplicative iteration (one step when K == N; the gap is recorded).
# Bounds only: no simulation. As a check that the draws are the same as Exp 5, the A value of the same probes with UNIFORM
# weights is recomputed and compared with exp5_gain.csv (`single_pass` / `seed_uniform`).
#
#   julia --project=experiments experiments/run_probes_vs_weights.jl     # -> results/probes_vs_weights.csv (about a minute)

include(joinpath(@__DIR__, "common.jl"))
using CSV, DataFrames, LinearAlgebra, Statistics

const PVW_PATH = joinpath(@__DIR__, "results", "probes_vs_weights.csv")
const PVW_SCALES = ((1, "0.05-0.3"), (10, "0.005-0.03"), (100, "0.0005-0.003"))

function run_probes_vs_weights(; path = PVW_PATH, exp5_path = joinpath(@__DIR__, "results", "exp5_gain.csv"))
    exp5 = CSV.read(exp5_path, DataFrame)
    ref = Dict((r.family, r.N, r.r, r.noise, r.theta_range, r.design) => r.value for r in eachrow(exp5))
    rows = NamedTuple[]
    for family in FAMILIES, noise in (BitFlip(), Depolarizing()), (scale, tag) in PVW_SCALES, N in sort(N_GRID[family]), r in 1:10
        noise_tag = String(_noise_tag(noise))
        naive = noise isa BitFlip ? "single_pass" : "seed_uniform"
        haskey(ref, (String(family), N, r, noise_tag, tag, naive)) || continue        # cell not in Exp 5 (line stopped)
        edges, terminals, θ0 = draw(family, N, r; grid = N_GRID[family])
        θ = θ0 ./ scale
        net = network(edges, terminals, θ, noise)
        q = shrink.(Ref(noise), θ)
        X = noise isa BitFlip ? Matrix{Int}(I, N, N) : out_and_back_seed(net)
        uniform = a_value(Design(ones(size(X, 1)), X, q, :A), noise)
        p, gap = multiplicative_design(X, q, :A; iters = 10_000, tol = 1e-12)
        optw = a_value(Design(p, X, q, :A), noise)
        exp5_uniform = ref[(String(family), N, r, noise_tag, tag, naive)]
        push!(rows, (family = String(family), N = N, r = r, noise = noise_tag, theta_range = tag,
                     design = noise isa BitFlip ? "bypass_optimal_weights" : "out_and_back_optimal_weights",
                     value = optw, kw_gap = gap, uniform_value = uniform,
                     uniform_matches_exp5 = isapprox(uniform, exp5_uniform; rtol = 1e-9)))
    end
    df = DataFrame(rows)
    CSV.write(path, df)
    println("wrote ", path, ": ", nrow(df), " cells; uniform values match Exp 5 on ", count(df.uniform_matches_exp5), "; max KW gap ",
            maximum(df.kw_gap))
    return df
end

if abspath(PROGRAM_FILE) == @__FILE__
    run_probes_vs_weights()
end

# Strata scoring engine - Ruby port of the verified PowerShell engine (engine.ps1).
# NOTE: Ruby is not installed on this machine, so this port has NOT been executed.
# The formulas mirror the PowerShell version exactly, which was run and verified.

require 'json'

module StrataScoring
  # ASSUMPTION - not verified game data. Replace with the real XP curve.
  ATTEMPTS_PER_TIER = 120

  def self.success_at(recipe, tier)
    factor = 0.55 + 0.45 * (tier / 10.0)
    s = recipe['max_success'] * factor
    return 1.0 if s > 1.0
    return 0.05 if s < 0.05
    s
  end

  # Share of the player base that can actually attempt this recipe (percent).
  def self.broadness(recipe, dist)
    (recipe['max_tier'] - 1).to(9).sum { |i| dist[i] }
  end

  def self.score(recipes, tier, dist)
    max_bpm = 0; max_minutes = 0; max_cost = 0
    recipes.each do |r|
      s = success_at(r, tier)
      bpm = (r['output_price'] * s - r['input_cost']) / r['minutes_per_attempt']
      mins = (r['target_qty'] / s) * r['minutes_per_attempt']
      max_bpm = bpm if bpm > max_bpm
      max_minutes = mins if mins > max_minutes
      max_cost = r['input_cost'] if r['input_cost'] > max_cost
    end

    recipes.map do |r|
      s = success_at(r, tier)
      bpm = (r['output_price'] * s - r['input_cost']) / r['minutes_per_attempt']
      mins = (r['target_qty'] / s) * r['minutes_per_attempt']

      gain = bpm > 0 ? (bpm / max_bpm) * 10.0 : 0.0
      skill = [r['max_tier'] - tier, 0].max
      capital = (r['input_cost'] / max_cost) * 10.0
      time = (mins / max_minutes) * 10.0
      cost = (skill + capital + time) / 3.0
      b = broadness(r, dist)

      {
        id: r['id'], name: r['name'], tier: r['max_tier'],
        input_cost: r['input_cost'], output_price: r['output_price'],
        minutes_per_attempt: r['minutes_per_attempt'],
        success: s, profit: bpm * (r['target_qty'] / s), minutes: mins, bpm: bpm,
        gain: gain, cost: cost, broad: b,
        # Personal Worth: what should THIS player craft.
        pw: 0.5 * gain + 0.5 * (10 - cost),
        # Worth-It Score: what should the SITE feature for the widest audience.
        wi: 0.4 * gain + 0.35 * (10 - cost) + 0.25 * (b / 10.0),
        locked: r['max_tier'] > tier,
        loss: bpm <= 0
      }
    end
  end

  def self.recommend(recipes, tier, dist)
    rows = score(recipes, tier, dist)
    craftable = rows.reject { |r| r[:locked] }          # hard gate, not a soft penalty
    profitable = craftable.reject { |r| r[:loss] }.sort_by { |r| -r[:pw] }
    training   = craftable.select { |r| r[:loss] }.sort_by { |r| r[:cost] }

    # Unverified: BDO mastery XP may not accrue from recipes far below your tier.
    # If so this must filter to recipes at the player's tier band instead.
    grind = profitable.first || training.first
    path = nil
    if grind && tier < 10
      net_per_attempt = grind[:input_cost] - grind[:output_price] * grind[:success]
      path = {
        recipe: grind[:name],
        attempts: ATTEMPTS_PER_TIER,
        minutes: ATTEMPTS_PER_TIER * grind[:minutes_per_attempt],
        net_cost: ATTEMPTS_PER_TIER * net_per_attempt
      }
    end

    {
      tier: tier,
      profit_pick: profitable.first,
      training_pick: training.first,
      grind_path: path,
      unlocked_at_next_tier: rows.select { |r| r[:tier] == tier + 1 }.max_by { |r| r[:wi] },
      ranking: rows.sort_by { |r| -r[:pw] }
    }
  end
end

if $PROGRAM_NAME == __FILE__
  data = JSON.parse(File.read(File.join(__dir__, '..', 'data', 'recipes.sample.json')))
  dist = data['player_distribution']
  [1, 3, 5, 8, 10].each do |tier|
    rec = StrataScoring.recommend(data['recipes'], tier, dist)
    puts "tier #{tier}"
    puts "  profit pick  : #{rec[:profit_pick] ? rec[:profit_pick][:name] : 'none - all craftable recipes run at a loss'}"
    puts "  training pick: #{rec[:training_pick] ? rec[:training_pick][:name] : 'none'}"
    if rec[:grind_path]
      puts "  grind path     : #{rec[:grind_path][:recipe]} - #{rec[:grind_path][:minutes]} min, " \
           "#{rec[:grind_path][:net_cost].round} net cost per tier point"
    end
    puts "  next unlock    : #{rec[:unlocked_at_next_tier] ? rec[:unlocked_at_next_tier][:name] : 'max tier'}"
    puts ''
  end
end

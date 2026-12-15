# Strata scoring engine — BDO realisation of the VPM / WI framework.
#
# Three numbers per recipe, at the PLAYER's tier:
#   BPM  (Benefit Per Minute) — profit per in-game minute, failure-adjusted.
#   PW   (Personal Worth)     — gain + cost at YOUR tier. What should I craft?
#   WI   (Worth-It Score)     — gain + cost + broadness. What should the SITE feature?
#
# Rules that bdolytics breaks and this engine does not:
#   1. A recipe above your tier is LOCKED, not "expensive". Hard gate.
#   2. Loss-making recipes are training picks, not profit picks. They never
#      win a profit ranking, but they do answer "how do I reach the next tier".
#
# PLACEHOLDER DATA — dataset is illustrative. attempts_per_tier is an assumption,
# not verified game data.

param(
  [string]$DataPath = 'C:\Users\B1NDL\Documents\Strata\Workspace\data\recipes.sample.json',
  [string]$Tiers    = '1,3,5,8,10'
)

$data    = Get-Content $DataPath -Raw | ConvertFrom-Json
$dist    = $data.player_distribution   # index 0 = tier 1
$recipes = $data.recipes
$attemptsPerTier = 120                 # ASSUMPTION — replace with real XP curve

function SuccessAt($r, $tier) {
  $factor = 0.55 + 0.45 * ($tier / 10)
  $s = $r.max_success * $factor
  if ($s -gt 1.0) { $s = 1.0 }
  if ($s -lt 0.05) { $s = 0.05 }
  return $s
}

function Broadness($r) {
  $sum = 0
  for ($i = $r.max_tier - 1; $i -lt 10; $i++) { $sum += $dist[$i] }
  return $sum
}

# bdolytics mode: max tier, 100% success, no tier gate, no time barrier.
function BdolyRank($rs) {
  $best = 0
  foreach ($r in $rs) { $p = $r.output_price - $r.input_cost; if ($p -gt $best) { $best = $p } }
  $out = @()
  foreach ($r in $rs) {
    $p = $r.output_price - $r.input_cost
    $out += [pscustomobject]@{ id = $r.id; name = $r.name; score = ($p / $best) * 10 }
  }
  return $out | Sort-Object -Property score -Descending
}

function ScoreTier($rs, $tier) {
  $maxBpm = 0; $maxMin = 0; $maxCost = 0
  foreach ($r in $rs) {
    $s = SuccessAt $r $tier
    $bpm = ($r.output_price * $s - $r.input_cost) / $r.minutes_per_attempt
    $m = ($r.target_qty / $s) * $r.minutes_per_attempt
    if ($bpm -gt $maxBpm) { $maxBpm = $bpm }
    if ($m -gt $maxMin) { $maxMin = $m }
    if ($r.input_cost -gt $maxCost) { $maxCost = $r.input_cost }
  }

  $rows = @()
  foreach ($r in $rs) {
    $s = SuccessAt $r $tier
    $bpm = ($r.output_price * $s - $r.input_cost) / $r.minutes_per_attempt

    $gain = 0
    if ($bpm -gt 0) { $gain = ($bpm / $maxBpm) * 10 }

    $skill = $r.max_tier - $tier
    if ($skill -lt 0) { $skill = 0 }
    $mins = ($r.target_qty / $s) * $r.minutes_per_attempt
    $capital = ($r.input_cost / $maxCost) * 10
    $time = ($mins / $maxMin) * 10
    $cost = ($skill + $capital + $time) / 3

    $b = Broadness $r
    $locked = $r.max_tier -gt $tier
    $loss = $bpm -le 0

    $rows += [pscustomobject]@{
      id      = $r.id
      name    = $r.name
      tier    = $r.max_tier
      input_cost = $r.input_cost
      minutes_per_attempt = $r.minutes_per_attempt
      output_price = $r.output_price
      success = $s
      profit  = $bpm * ($r.target_qty / $s)
      minutes = ($r.target_qty / $s) * $r.minutes_per_attempt
      bpm     = $bpm
      gain    = $gain
      cost    = $cost
      broad   = $b
      pw      = 0.50 * $gain + 0.50 * (10 - $cost)
      wi      = 0.40 * $gain + 0.35 * (10 - $cost) + 0.25 * ($b / 10)
      locked  = $locked
      loss    = $loss
    }
  }
  return $rows
}

$bdoly = BdolyRank $recipes
$bdolyRank = @{}
$i = 0
foreach ($b in $bdoly) { $i++; $bdolyRank[$b.id] = $i }

foreach ($t in ($Tiers -split ',')) {
  $tier = [int]$t
  $rows = ScoreTier $recipes $tier

  # Profitable AND craftable — the only set a real player can actually pick.
  $live = @($rows | Where-Object { -not $_.locked -and -not $_.loss } | Sort-Object -Property pw -Descending)
  $training = @($rows | Where-Object { -not $_.locked -and $_.loss } | Sort-Object -Property cost)
  $lockedRows = @($rows | Where-Object { $_.locked } | Sort-Object -Property tier)

  # Engine rank is the ranking a player at THIS tier sees.
  $engineRank = @{}
  $rank = 0
  foreach ($r in $live) { $rank++; $engineRank[$r.id] = $rank }

  "player tier $tier"
  '{0,-24} {1,5} {2,6} {3,10} {4,7} {5,6} {6,6} {7,5} {8,7}' -f `
    'recipe', 'req', 'succ', 'profit', 'minutes', 'PW', 'WI', 'rank', 'vsBD'
  '-' * 82

  foreach ($r in (@($live) + @($training) + @($lockedRows))) {
    $flag = '   -'
    if ($engineRank[$r.id]) {
      $delta = $bdolyRank[$r.id] - $engineRank[$r.id]
      if ($delta -ge 2)  { $flag = '^^' + $delta }      # bdolytics overrates this
      elseif ($delta -le -2) { $flag = 'vv' + (-$delta) }
      else { $flag = '  =' }
    }
    $state = 'craftable'
    if ($r.locked) { $state = 'LOCKED' }
    elseif ($r.loss) { $state = 'training' }
    '{0,-24} {1,5} {2,6} {3,10} {4,7} {5,6} {6,6} {7,5} {8,7}' -f `
      $r.name, $r.tier, ('{0:P0}' -f $r.success), ('{0:N0}' -f $r.profit),
      ('{0:N1}' -f $r.minutes), ('{0:N1}' -f $r.pw), ('{0:N1}' -f $r.wi),
      $(if ($engineRank[$r.id]) { $engineRank[$r.id] } else { '   -' }), $flag
    '  ' + $state
  }

  ''
  if ($live.Count -gt 0) { 'profit pick   : ' + $live[0].name }
  else { 'profit pick     : none - everything at tier ' + $tier + ' runs at a loss' }

  if ($training.Count -gt 0) {
    $tr = $training[0]
    'training pick   : ' + $tr.name + '  (runs at a loss, ' + ('{0:N0}' -f $tr.cost) +
      ' effort units; cheapest way to climb)'
  }

  if ($tier -lt 10) {
    $next = $tier + 1
    $cheapest = $rows | Where-Object { $_.tier -le $tier } | Sort-Object -Property input_cost | Select-Object -First 1
    if ($cheapest) {
      $netPerAttempt = $cheapest.input_cost - $cheapest.output_price * $cheapest.success
      'path to tier ' + $next + '   : ' + $cheapest.name + ' - ' + $attemptsPerTier +
        ' attempts, ' + ('{0:N0}' -f ($attemptsPerTier * $cheapest.minutes_per_attempt)) +
        ' min, ' + ('{0:N0}' -f ($attemptsPerTier * $netPerAttempt)) + ' net cost to climb'
    }
    $gate = @($rows | Where-Object { $_.tier -eq $next } | Sort-Object -Property wi -Descending)
    if ($gate.Count -gt 0) { 'unlocks at tier ' + $next + '  : ' + $gate[0].name }
  }

  'bdoly pick        : ' + $bdoly[0].name
  ''
  ''
}

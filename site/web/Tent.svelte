<!-- One felt tent. Its door opens and closes, and there is light inside. -->
<script lang="ts">
  let { open = false }: { open?: boolean } = $props()

  const id = $props.id()
  const diamonds = Array.from({ length: 12 }, (_, i) => -47 + (i + 0.5) * 7.83)
  const ribs = [-1, -0.5, 0, 0.5, 1]
  const body =
    'M-47 0L-49 -33.1C-40 -56.2 -21 -68.4 -10 -69.8L10 -69.8C21 -68.4 40 -56.2 49 -33.1L47 0Z'
</script>

<svg viewBox="-52 -82 104 82" aria-hidden="true" class:open>
  <clipPath id="{id}-body"><path d={body} /></clipPath>
  <clipPath id="{id}-door"><path d="M-12.5 1V-22.5a6 6 0 0 1 6 -6h13a6 6 0 0 1 6 6V1Z" /></clipPath>
  <path class="halo" d="M-10 -79h20v9.200C21 -68.4 40 -56.2 49 -33.1L47 0H-47L-49 -33.1C-40 -56.2 -21 -68.4 -10 -69.800Z" />
  <rect class="felt" x="-9.500" y="-78.500" width="19" height="6.100" rx="2.500" />
  <path class="felt" d={body} />
  <g clip-path="url(#{id}-body)" class="cuts">
    <path d="M-55 -33.100H55" stroke-width="3.200" />
    <path d="M-55 -25.800H55M-55 -12H55" stroke-width="1.900" />
    {#each ribs as rib (rib)}<path d="M{rib * 10} -68.400L{rib * 41} -36.300" stroke-width="2" />{/each}
    {#each diamonds as x (x)}<path class="hole" d="M{x - 2.800} -18.900L{x} -23.500L{x + 2.800} -18.900L{x} -14.300Z" />{/each}
  </g>
  <path class="frame" d="M-15.400 0V-22.500a8.900 8.900 0 0 1 8.900 -8.900h13a8.900 8.900 0 0 1 8.900 8.900V0Z" />
  <g clip-path="url(#{id}-door)">
    <rect class="light" x="-13" y="-29" width="26" height="30" />
    <g class="flap">
      <rect class="felt" x="-13" y="-29" width="26" height="30" />
      <path class="hole" d="M-7 -14L0 -23L7 -14L0 -5ZM-3.500 -14L0 -9.500L3.500 -14L0 -18.500Z" fill-rule="evenodd" />
    </g>
  </g>
</svg>

<style>
  svg {
    display: block;
    width: 100%;
    overflow: visible;
  }

  .felt {
    fill: var(--wool);
  }

  .halo {
    fill: var(--madder);
    stroke: var(--madder);
    stroke-width: 7;
  }

  .cuts {
    stroke: var(--madder);
    fill: none;
  }

  .hole {
    fill: var(--madder);
    stroke: none;
  }

  .frame {
    fill: var(--madder);
  }

  .light {
    fill: var(--weld);
  }

  .flap {
    transform-origin: 12.5px 0;
    transition: transform 0.7s var(--ease);
  }

  .open .flap {
    transform: scaleX(0.3);
  }

  @media (prefers-reduced-motion: reduce) {
    .flap {
      transition: none;
    }
  }
</style>

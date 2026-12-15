#import "@preview/lovelace:0.3.1": *
#import "@preview/fletcher:0.5.8" as fletcher: diagram, edge, node
#import "@preview/lilaq:0.6.0" as lq
#import "templates/report.typ": appendix, report
#show link: it => underline(text(fill: blue.darken(20%), it))

// A clickable short commit hash, linking to the commit on GitHub
#let commit(repo, sha, short: 9) = link(
  "https://github.com/" + repo + "/commit/" + sha,
  raw(sha.slice(0, short)),
)
#let gh(repo, body) = link("https://github.com/" + repo, body)

#show: report.with(
  title: [How Loose Are the Bounds? Exact Bug Finding Probabilities for a Virtio
    Virtqueue],
  professor: [Ehab Elmallah],
)

= Problem Context

Concurrent programs are notoriously difficult to debug due to the
nondeterministic nature of concurrency bugs, which are bugs that depend on
either ordering conditions or atomicity conditions. Consider the following
simplified example that consists of two threads accessing a counter $C$ in
shared memory under a sequentially consistent memory model, one that doubles the
counter, and one that resets it (although with a bug):


#figure(
  kind: "algorithm",
  supplement: [Algorithm],
  grid(
    columns: 2,
    gutter: 2em,
    align: top + left,
    pseudocode-list(booktabs: true, title: [*Thread 1*])[
      + *loop*
        + *if* $C >= 2^10$ *then* Abort() <line:check>
        + *else* $C <- 1$ <line:reset>
      + *end*
    ],
    pseudocode-list(booktabs: true, title: [*Thread 2*])[
      + *loop*
        + $C <- C dot 2$ <line:double>
      + *end*
    ],
  ),
  caption: [A simple concurrency bug. Initially $C = 1$.],
) <alg:conc-bug>

To hit the bug, thread 2 must double the counter 10 times in a row, with no
reset from thread 1 in between, before thread 1 next runs its check. Assume both
threads can make progress the entire time and the scheduler picks each one with
probability $p = 1/2$. After each reset, the next 10 steps all go to thread 2
with probability $1/2^10$, so the bug is extremely unlikely to show up
consistently. The order in which threads run is decided by a _scheduling_
policy. At each step, the scheduler picks an enabled thread to run. If no thread
is enabled, the program has either completed or deadlocked. @fig:sched-tree
shows a simplified view of the scheduler at two adjacent scheduling steps $s$
and $s + 1$:

// AI Prompt:
// Please provide me with a figure of two small trees stacked vertically (not
// side by side). The depth is the scheduling decision point $s$, the first tree
// shows the decision at step $s$ and the second at step $s + 1$. The tree
// should be the same between the two figures, and a table to the right of each
// should show the current probability of picking either thread. In the second,
// assume thread 2 is not enabled, so remove its edge and child node. Use
// fletcher, shade the node where the decision is currently being made

#let sched-tree(cur, path, disabled: ()) = {
  // Binary tree over rows s-1 .. s+2. Left child is "schedule thread 1", right
  // child is "schedule thread 2". Only the first node at s+1 is expanded to
  // s+2, the other leaves get dotted stubs to show the tree continues. `cur` is
  // the (x, depth) of the node where the decision is being made, `path` is the
  // list of edges already taken to reach it, and a node in `disabled` has
  // thread 2 not enabled, so its T_2 edge and child are left out.
  let children(n) = {
    let (x, d) = n
    if d == 0 { ((1, 1), (5, 1)) } else if d == 1 {
      ((x - 1, 2), (x + 1, 2))
    } else if n == (0, 2) { ((-1, 3), (1, 3)) } else { () }
  }
  // visible (parent, child, k) edges, k = 0 for T_1 and 1 for T_2
  let walk(n) = children(n)
    .enumerate()
    .filter(((k, c)) => not (k == 1 and n in disabled))
    .fold((), (acc, (k, c)) => acc + ((n, c, k),) + walk(c))
  let edges = walk((3, 0))
  let nodes = ((3, 0),) + edges.map(e => e.at(1))
  let dotted = (paint: gray, dash: "dotted")
  diagram(
    spacing: (0.32cm, 0.6cm),
    node-stroke: 0.6pt,
    node-shape: circle,
    node-inset: 4pt,
    // depth labels
    ..range(4).map(d => node(
      (-2, d),
      text(size: 0.85em, ($s - 1$, $s$, $s + 1$, $s + 2$).at(d)),
      stroke: none,
    )),
    ..nodes.map(n => node(
      n,
      [],
      radius: 5pt,
      fill: if n == cur { gray.darken(30%) } else { white },
    )),
    ..edges.map(((a, b, k)) => edge(
      a,
      b,
      "-|>",
      text(size: 0.75em, if k == 0 { $T_1$ } else { $T_2$ }),
      label-side: if k == 0 { right } else { left },
      stroke: if path.contains((a, b)) { 1.3pt } else { 0.5pt + gray },
    )),
    // the tree continues below each leaf
    ..nodes
      .filter(n => children(n) == ())
      .map(((x, d)) => (
        edge((x, d), (x - 0.4, d + 0.4), stroke: dotted),
        edge((x, d), (x + 0.4, d + 0.4), stroke: dotted),
      ))
      .flatten(),
  )
}

#let sched-panel(cur, path, probs: ($1 / 2$, $1 / 2$), disabled: ()) = grid(
  columns: 2,
  column-gutter: 2.5em,
  align: horizon,
  sched-tree(cur, path, disabled: disabled),
  table(
    columns: 2,
    align: (left, center),
    stroke: none,
    table.hline(),
    table.header([*Thread*], [*Prob.*]),
    table.hline(stroke: 0.5pt),
    [$T_1$], probs.at(0),
    [$T_2$], probs.at(1),
    table.hline(),
  ),
)

#figure(
  kind: image,
  grid(
    columns: 1,
    row-gutter: 0.4em,
    sched-panel((1, 1), (((3, 0), (1, 1)),)),
    [(a) Decision at step $s$],
    v(0.2em),
    sched-panel(
      (0, 2),
      (((3, 0), (1, 1)), ((1, 1), (0, 2))),
      probs: ($1$, $0$),
      disabled: ((0, 2),),
    ),
    [(b) Decision at step $s + 1$, where $T_2$ is not enabled],
  ),
  caption: [Scheduling decisions at steps $s$ and $s + 1$. The shaded node is
    the current decision, and bold edges the decisions already taken.],
) <fig:sched-tree>


A natural question that arises is how effective different scheduling algorithms
are at surfacing bugs. Answering this question with arbitrary programs is
challenging, as the state space explodes with the number of threads $n$ and
scheduling points $k$. To address this challenge, I do several things:

First, I choose a protocol that can be well represented by 2 threads
communicating over shared memory. Devices communicating with their respective
drivers fit this model well, and also have the benefit of being notoriously
difficult to debug. I decided to use a _paravirtualized_ device, which is a
device used in virtual machines to replace real physical hardware for
performance benefits. The specific device I chose is a virtqueue, which follows
the Virtio specification. The benefit of using this device is that its
communication patterns, and thus its state transitions, are well defined by the
spec. @fig:virtqueue shows a simplified example of a virtqueue, consisting of
(a) a descriptor table containing buffers the device/driver read and write, (b)
the available ring, which the driver posts chains to for the device to analyze
at a future point in time, (c) the used ring, which the device posts chains to
for the driver to process at a later point in time, and (d), the notification
mechanisms the driver and device use to notify each other of events.

// AI Prompt:
// Please provide me with a figure of a simplified split virtqueue between a
// driver (left) and a device (right). Show (a) the descriptor table, (b) the
// available ring, which the driver writes and the device reads, (c) the used
// ring, which the device writes and the driver reads, and (d) the
// notifications (driver kicks the device, device interrupts the driver). The
// ring entries should point at the descriptor chains they refer to. Use
// fletcher

#{
  let cw = 1.6cm // cell width
  let ch = 0.6cm // cell height
  let cell(pos, body, fill: white) = node(
    pos,
    body,
    width: cw,
    height: ch,
    fill: fill,
    shape: rect,
  )
  let head = gray.lighten(75%)
  let gap-x = 2.1cm
  let gap-y = 0.9cm
  // spacers fix the size of rows and columns that hold no cells
  let hspace(x) = node((x, 5), [], width: gap-x, stroke: none)
  let vspace(y, h) = node((4, y), [], width: 0pt, height: h, stroke: none)
  let lane = (dash: "dashed", thickness: 0.6pt)
  // zero-width overlay centred on column 4, so it does not widen the column
  let overlay(y, body) = node(
    (4, y),
    place(center + horizon, box(width: 5 * cw, align(center, body))),
    width: 0pt,
    height: ch,
    inset: 0pt,
    stroke: none,
  )
  let title(y, body) = overlay(y, text(size: 0.95em, body))

  figure(
    kind: image,
    text(size: 0.8em, diagram(
      spacing: 0pt,
      node-stroke: 0.6pt,
      edge-stroke: 0.7pt,
      // layout: columns 0 and 8 are the driver and device, 2..6 the cells
      node((0, 5), [], width: 1.7cm, stroke: none),
      node((8, 5), [], width: 1.7cm, stroke: none),
      hspace(1),
      hspace(7),
      vspace(-2, gap-y),
      vspace(-1, ch),
      vspace(1, gap-y),
      vspace(8, gap-y),
      vspace(10, ch),
      vspace(11, gap-y),
      node(enclose: ((0, 0), (0, 9)), [*Driver*], name: <drv>, fill: head),
      node(enclose: ((8, 0), (8, 9)), [*Device*], name: <dev>, fill: head),

      // (b) available ring: the driver posted chain 3, then chain 0
      title(-1, [(b) Available ring]),
      cell((2, 0), [idx: 2], fill: head),
      cell((3, 0), [3]),
      cell((4, 0), [0]),
      cell((5, 0), []),
      cell((6, 0), []),

      // (a) descriptor table
      overlay(2, rect(
        width: 5 * cw,
        height: ch,
        fill: head,
        stroke: 0.6pt,
        align(center + horizon, [(a) Descriptor table]),
      )),
      ..([\#], [addr], [len], [flags], [next])
        .enumerate()
        .map(((i, h)) => cell((2 + i, 3), emph(h), fill: head)),
      ..(
        ([0], [0x1000], [16], [NEXT], [1]),
        ([1], [0x2000], [512], [WRITE], [--]),
        ([2], [], [], [], []),
        ([3], [0x3000], [256], [WRITE], [--]),
      )
        .enumerate()
        .map(((r, row)) => row
          .enumerate()
          .map(((i, c)) => cell(
            (2 + i, 4 + r),
            c,
            fill: if i == 0 { head } else { white },
          )))
        .flatten(),

      // (c) used ring: the device has returned chain 3
      cell((2, 9), [idx: 1], fill: head),
      cell((3, 9), [(3, 256)]),
      cell((4, 9), []),
      cell((5, 9), []),
      cell((6, 9), []),
      title(10, [(c) Used ring]),

      // ring entries point at the head of their descriptor chain
      edge((3, 0), (3, 0.7), (1.2, 0.7), (1.2, 7), (2, 7), "-|>"),
      edge((4, 0), (4, 1.3), (1.5, 1.3), (1.5, 4), (2, 4), "-|>"),
      edge((3, 9), (3, 8), (6.5, 8), (6.5, 7), (6, 7), "-|>"),

      // who writes and reads each ring
      edge((0, 0), (2, 0), "-|>", [post], snap-to: (<drv>, auto)),
      edge((6, 0), (8, 0), "-|>", [read], snap-to: (auto, <dev>)),
      edge((8, 9), (6, 9), "-|>", [complete], snap-to: (<dev>, auto)),
      edge((2, 9), (0, 9), "-|>", [reclaim], snap-to: (auto, <drv>)),

      // (d) notifications
      edge(
        <drv>,
        (0, -2),
        (8, -2),
        <dev>,
        "-|>",
        stroke: lane,
        label: [(d) kick],
        label-pos: 0.5,
        label-side: left,
      ),
      edge(
        <dev>,
        (8, 11),
        (0, 11),
        <drv>,
        "-|>",
        stroke: lane,
        label: [(d) interrupt],
        label-pos: 0.5,
        label-side: left,
      ),
    )),
    caption: [A simplified split virtqueue. The driver has posted the chains
      starting at descriptors 3 and 0, and the device has completed chain 3,
      writing 256 bytes.],
  )
} <fig:virtqueue>

Second, devices can communicate with their respective drivers for an arbitrary
amount of time. If I kept this characteristic, the tree would be extremely deep,
as it would only revisit earlier states once the available and used indexes had
wrapped around their boundary at $2^16$. To address this, I limit the number of
_lifecycles_ in the model, which is the number of chains posted by the driver,
handled by the device, and then reclaimed by the driver. Doing so caps the depth
of the model and keeps its exact analysis tractable.

Finally, I limit myself to a small set of scheduling algorithms to analyze:

1. Random walks, both uniform and skewed towards one side (see @sec:schedulers)
2. Probabilistic Concurrency Testing (see @sec:pct)

= Research Questions

Given four real virtqueue bugs planted into a simplified model, I answer two
questions:

+ Which scheduling algorithm exposes each bug with the highest probability in a
  single run, and does the answer depend on the bug or the configuration?
+ PCT guarantees a lower bound on that probability. How far is the true
  probability above the bound, and what makes it loose?

= Prior Work

== Learning from Mistakes <sec:learning>

#cite(<lu2008learning>, form: "author") studied 105 randomly selected
concurrency bugs from four large open source projects (MySQL, Apache, Mozilla
and OpenOffice), of which 74 were non-deadlock bugs and 31 were deadlocks. They
found that 97% (72 of 74) of the non-deadlock bugs fall into one of two
patterns. In an _atomicity violation_, a sequence of accesses that one thread
assumes runs uninterrupted is interleaved with a conflicting access from another
thread. In an _order violation_, one access is assumed to happen before another
but nothing enforces that order. The remaining bugs are deadlocks, where threads
wait on each other circularly to release resources. Order violations made up a
third (32%) of the non-deadlock bugs.

The results I rely on concern how bugs _manifest_, that is, how much of an
execution needs to be controlled to trigger the bug:

- 96% (101 of 105) of the bugs involve no more than two threads.
- 66% (49 of 74) of the non-deadlock bugs involve concurrent accesses to a
  single variable.
- 97% (30 of 31) of the deadlocks involve two threads waiting on at most two
  resources.
- 92% of the bugs are guaranteed to manifest once a certain partial order among
  at most four memory accesses (or resource acquisitions and releases, for
  deadlocks) is enforced. This is 90% (67 of 74) of the non-deadlock bugs and
  97% (30 of 31) of the deadlocks.

These results are what make my approach feasible beyond the one device I study.
If most real bugs need only two threads and a handful of ordered accesses, then
a model with exactly two parties, a driver and a device, and a small bounded
number of requests still contains the patterns most real bugs follow, even
though it explores a tiny fraction of the real system's state space. Every
virtio device (network, block, console, vsock and so on) uses the same virtqueue
transport between one driver and one device, so the same model applies to them.
The bugs it cannot express fall into the remaining few percent, such as the
`vhost` version of bug 4 (@sec:bugs), which needs a third task.

== CHESS <sec:chess>

CHESS @musuvathi2008finding is a tool for finding and reproducing concurrency
bugs in existing programs. Its harness, which I used as the reference for mine,
takes control of every scheduling decision in a test. It distinguishes two
sources of nondeterminism: _input_ nondeterminism, such as the initial state of
memory and the results of system calls, and _interleaving_ nondeterminism, the
order in which threads run. CHESS leaves inputs to the test: each test must
start from the same initial state and terminate, so it can be run again and
again, each time under a different schedule. Interleavings are controlled by the
scheduler.

The scheduler gets control by redirecting every call to a synchronization
primitive (locks, events, atomic operations and so on) to a wrapper. Before each
such call, the wrapper hands control to the scheduler, so every synchronization
operation is a _scheduling point_ where CHESS picks which thread runs next. The
wrappers have three jobs:

+ Determine whether the call can block. A wrapper first tries the non-blocking
  version of the call, and if the resource is unavailable, it removes the thread
  from the set of _enabled_ threads and adds it to the threads waiting on that
  resource. An operation that releases the resource makes those threads enabled
  again.
+ Label the call with the thread, the resource and the operation, which CHESS
  uses to build the happens-before graph of the execution.
+ Tell the scheduler when threads are created and terminate.

My harness follows the same design for a virtqueue. The driver and the device
are the two threads, and every access to shared guest memory, every notification
and every wait is a scheduling point. The scheduler picks one enabled thread,
performs that one access, and repeats, so memory is sequentially consistent and
every access happens in the order the scheduler chose. Waiting for a
notification works like a blocking call in CHESS: a thread that waits is not
enabled until the other side notifies it, and a notification only makes the
waiting thread enabled, never forces a switch. A run ends when both threads
halt, when a check fails, or when no thread is enabled, which is how a lost
notification shows up as a deadlock. Each run starts from zeroed memory with a
fixed number of requests, so it always terminates and starts from the same
state, and its scheduling decisions are recorded so a failing run can be
replayed.

I depart from CHESS in how the scheduler gets control. Instead of intercepting
calls, the driver and device are written as _sans-IO_ state machines, which are
covered in @sec:sans-io.

== PCT <sec:pct>

Probabilistic Concurrency Testing (PCT) @burckhardt2010randomized is a
randomized scheduler that guarantees a lower bound on the probability of finding
a bug in each run. It characterizes bugs by their _depth_ $d$: the minimum
number of ordering constraints between instructions of different threads that is
sufficient to trigger the bug, however the rest of the execution is scheduled.
Order violations generally have depth 1, while atomicity violations and
deadlocks between two threads generally have depth 2, although this
classification is not strict.

Given $n$ threads executing at most $k$ steps in total, PCT works as follows:

+ Assign the priorities $d, d + 1, dots, d + n - 1$ to the threads in a random
  order.
+ Pick $d - 1$ priority change points $k_1, dots, k_(d-1)$ uniformly at random
  from $[1, k]$.
+ At each step, run the enabled thread with the highest priority. When the
  execution reaches step $k_i$, lower the running thread's priority to $d - i$.

For a bug of depth $d$, each run finds it with probability at least
$ 1 / (n k^(d - 1)), $
so at least $1 \/ n$ for $d = 1$ and $1 \/ (n k)$ for $d = 2$. A uniformly
random scheduler has no such guarantee. A bug that needs one thread to run for
$m$ steps in a row without interruption, as in @alg:conc-bug, is found with
probability exponentially small in $m$ (about $1 \/ 2^10$ there), while PCT's
bound depends only on $n$, $k$ and the bug's depth.

The bound assumes sequential consistency, since depth is defined over
interleavings. @gao2023probabilistic generalize PCT to weak memory models, where
an execution can include behaviours that no interleaving produces. I instead
keep sequential consistency and plant the two weak memory bugs (bugs 1 and 3,
@sec:bugs) as explicit reorderings in the model. The bound is also only a lower
bound, and how far the true probability is above it for the planted bugs is one
of the questions I answer.


= Methodology

My approach has four parts. First, I build a harness that runs a driver and a
device over one simulated split virtqueue, with every scheduling decision made
by a seeded scheduler. Second, I plant four real bugs, described in @sec:bugs,
into the device, one at a time. Third, I compute the exact probability $p_b$
that a single run of each scheduler exposes each bug, by enumerating every
reachable state of the model. Finally, I validate those exact values against
seeded runs of the harness.

== Building The Simulation

=== Sans IO State Machine <sec:sans-io>

CHESS gets control of the schedule by intercepting calls to synchronization
primitives in an existing program. I instead write the driver and the device as
_sans-IO_ state machines, so neither accesses shared memory directly. Instead,
each side declares the next operation it wants to perform, called an _effect_,
and is later given the result. The harness owns the shared memory and decides
when each effect happens. @fig:task shows the interface each side implements.

#figure(
  ```rust
  trait Task: Clone + Eq + Hash {
      type Fault;
      /// What this task does next. Depends only on `self`.
      fn effect(&self) -> Effect;
      /// Advance the task, given the outcome of its effect.
      fn complete(&mut self, result: EffectResult);
      /// A bug the task noticed about what it read, if any.
      fn violation(&self) -> Option<Self::Fault>;
  }
  ```,
  caption: [The interface the driver and the device implement (simplified).],
) <fig:task>

To take a step, the harness asks the chosen task for its effect, performs it
against shared memory, and hands the result back through `complete`, which moves
the task to its next program counter. The effects are listed in @tab:effects.
Apart from `Halt`, each one is a single access to shared state, so each step is
exactly one scheduling point. This gives a precise definition of a step, on
which both $p_b$ and PCT's $k$ depend.

#figure(
  text(size: 0.9em, table(
    columns: (auto, 1fr, auto),
    align: (left, left, left),
    stroke: none,
    inset: (x: 5pt, y: 4pt),
    table.hline(),
    table.header[*Effect*][*Meaning*][*Enabled when*],
    table.hline(stroke: 0.5pt),
    [`Read`], [read 2, 4 or 8 bytes of guest memory], [always],
    [`Write`], [write 2, 4 or 8 bytes of guest memory], [always],
    [`ReadDescriptor`], [read a whole descriptor in one access], [always],
    [`WriteDescriptor`], [write a whole descriptor in one access], [always],
    [`Notify`], [kick the device, or interrupt the driver], [always],
    [`Clear`], [discard a pending notification without blocking], [always],
    [`Wait`],
    [block until the other side notifies],
    [a notification is pending],
    [`Halt`], [the task has finished], [never],
    table.hline(),
  )),
  caption: [The effects a task can ask for. Each is one scheduling point.],
) <tab:effects>

I chose this design over intercepting calls for three reasons. First, the
scheduler controls execution without any instrumentation. Because the tasks
never run on their own, there are no threads to pause and no calls to intercept.
The harness runs exactly one effect per step, in the order the scheduler picks,
so memory is sequentially consistent by construction.

Second, the entire global state is an ordinary value. The driver, the device,
the shared memory, the two pending flags and a fault flag together make up the
state of the system, and all of it can be cloned, compared and hashed. Two equal
states have identical futures, so the harness can enumerate every reachable
state, merge the ones it has already seen, and solve for $p_b$ exactly
(@sec:analytical). This is much harder when the state lives in real threads.

Third, the exact analysis and the seeded runs share the same step function, so
any disagreement between them indicates a bug in the analysis or the sampling
rather than a difference between two models.

The main cost of this design is that each side has to be written by hand as a
state machine with explicit program counters. The driver has 11 program counters
(write a descriptor, write the available ring, publish `avail.idx`, read
`avail_event`, kick, and so on), and the device has a comparable number, plus a
few added by the planted bugs. Each program counter performs its local
computation and then requests exactly one effect, mirroring CHESS's decision to
execute local work atomically between scheduling points.

=== Schedulers <sec:schedulers>

A scheduler is consulted once per step, with the set of enabled tasks, and
returns the one to run. I compare four schedulers, summarized in
@tab:schedulers. The first three are _policies_: at each step, they assign a
probability to each enabled task, based only on the set of enabled tasks and the
task that ran last. When only one task is enabled, every policy runs it with
probability 1, so their parameters only matter when both the driver and the
device can step.

#figure(
  text(size: 0.9em, table(
    columns: (auto, 1.4fr, 1fr),
    align: (left, left, left),
    stroke: none,
    inset: (x: 5pt, y: 4pt),
    table.hline(),
    table.header[*Scheduler*][*Picks next, when both are enabled*][*Models*],
    table.hline(stroke: 0.5pt),
    [uniform], [each task with probability $1 \/ 2$], [a plain random walk],
    [biased($p$)],
    [the driver with probability $p$, the device with $1 - p$],
    [one side running faster than the other],

    [sticky($s$)],
    [the task that ran last with probability $s$, the other with $1 - s$],
    [long time slices],

    [PCT($d$)],
    [the enabled task with the highest priority, with $d - 1$ random priority
      drops],
    [a few badly timed preemptions],
    table.hline(),
  )),
  caption: [The schedulers I compare.],
) <tab:schedulers>

*Uniform* is the random walk of @fig:sched-tree and serves as the baseline.
*Biased($p$)* skews every decision towards one side, as if one side's processor
were faster or less loaded. *Sticky($s$)* instead keeps running whichever task
ran last: a switch happens with probability $1 - s$ at each step, so the number
of steps between switches is geometric with mean $1 \/ (1 - s)$. This resembles
an operating system scheduler that gives each thread a time slice. Sticky picks
uniformly on the first step, since no task has run yet. Both policies reduce to
uniform at a parameter of $1 \/ 2$, so each sweep includes the baseline.

Because all three depend only on the current global state (and, for sticky, the
last task), a run is a Markov chain over global states, which is what allows
$p_b$ to be computed exactly (@sec:analytical). Each policy is written once, as
a function from the enabled set (and the last task) to a distribution. The
analysis follows every branch of that distribution with its probability, and a
seeded run samples one branch per step from the same function.

*PCT($d$)* is not a policy in this sense. It draws all of its randomness up
front (a priority order and $d - 1$ change points), after which the run is
deterministic. Two runs that reach the same global state can choose differently
because their hidden priorities differ, so PCT does not form a Markov chain over
global states, and I handle it separately in @sec:analytical. I implemented it
exactly as `RandS` in Figure 7 of #cite(
  <burckhardt2010randomized>,
  form: "author",
), since that is the version for which the bound is proven. That version differs
from simpler descriptions of PCT in three ways:

- The change points $k_1, dots, k_(d-1)$ are drawn independently and uniformly
  from $[1, k]$, so two of them can be equal.
- Change point $k_i$ sets the thread's priority to $d - i$, based on its label
  $i$ rather than its position in time. A later change point can therefore leave
  a thread with a higher priority than an earlier one did.
- The thread demoted at $k_i$ is the one that just took step $k_i$, even if it
  is now blocked.

Every initial priority ($d, dots, d + n - 1$) is above every priority a demotion
can assign ($1, dots, d - 1$). PCT also needs $k$, the length of a run. If $k$
is set too large, most change points land after the run has ended, and PCT
effectively becomes a fixed priority scheduler. I set $k$ to the length of the
longest run in the model's state graph, which the analysis computes anyway, so
the bound $1 \/ (n k^(d - 1))$ I compare against uses the true worst case run
length of each configuration.

=== Controlling Nondeterminism <sec:determinism>

Following CHESS, I separate the two sources of nondeterminism in a run, inputs
and interleavings, and fix the first so that the scheduler controls the second
completely.

The inputs are fixed. Every run starts from the same initial state: zeroed guest
memory, the virtqueue laid out at address 0, and a fixed queue size $q$ and
request count $r$. The driver posts exactly $r$ requests and both sides halt
once they have all been reclaimed, so every run terminates, either at that point
or earlier in a deadlock or a fault. Nothing in the model reads a clock or makes
a system call.

Interleavings are left entirely to the scheduler. Because the tasks are sans-IO
state machines, the harness runs on a single operating system thread, and the
scheduler's choice is the only decision made during a run. In particular, a
notification never forces a switch: it only makes the waiting task enabled, and
the scheduler decides when it runs.

Every random choice a scheduler makes comes from one `ChaCha8Rng`, seeded with a
single 64 bit integer at the start of the run. The policies draw one uniform
number per step and pick a task from the distribution in @sec:schedulers, while
PCT draws its priority order and all of its change points from the generator
before the first step, and then uses no more randomness. I chose ChaCha8 over
faster generators such as `SmallRng` because its output is fully specified and
does not change across platforms or versions of the `rand` crate, so a seed
reproduces the same run on any machine. Validation runs use consecutive seeds:
run $i$ of an experiment uses seed $s_0 + i$.

Each run also records its trace, the task chosen at every step. Running the same
strategy with the same seed reproduces the trace exactly, so any failing run,
such as one of the deadlocks counted during validation, can be replayed step by
step and inspected.

The exact analysis uses no randomness at all, and enumerates states in a fixed
breadth first order, so it gives the same result on every run. Each experiment
also writes a manifest alongside its results, recording its parameters and the
commit it was built from (marked if the tree had uncommitted changes). Together
with the dependency versions pinned in `Cargo.lock`, this means every number in
@sec:results can be reproduced.


== Finding the Bugs to Plant <sec:bugs>

To ensure my simulation had strong external validity, I chose to plant bugs that
real virtqueue implementations have themselves run into. The bugs themselves are
taken from three `rust-vmm` based projects that implement the split virtqueue:
#link("https://github.com/rust-vmm")[`rust-vmm`] (the #gh(
  "rust-vmm/vm-virtio",
)[`vm-virtio`], #gh("rust-vmm/vhost")[`vhost`] and #gh(
  "rust-vmm/vhost-device",
)[`vhost-device`] repositories), #gh(
  "firecracker-microvm/firecracker",
)[Firecracker], and #gh("cloud-hypervisor/cloud-hypervisor")[Cloud Hypervisor].
I searched through commit messages for fences, memory ordering, the event index
fields, and lost or missed notifications, and searched the queue implementation
files for commits that added or changed a fence. A fix was kept if the bug it
repairs can be expressed with one driver, one device, and one queue, and if the
model can observe its failure, either as a deadlock (a lost notification leaves
both sides waiting) or as a fault raised by one side's checks (a stale
descriptor or an out of range head). @tab:bugs summarizes the 5 bugs I found and
their estimated depth. Bugs 1 to 4 are planted in the model and used in every
experiment. Bug 5 is a livelock, which the model cannot yet observe, so it is
not planted (@sec:limitations). The bugs themselves are analyzed below.

#figure(
  text(size: 0.9em, table(
    columns: (auto, 2fr, 1.5fr, 1fr, auto),
    align: (center, left, left, left, center),
    stroke: none,
    inset: (x: 5pt, y: 4pt),
    table.hline(),
    table.header[*\#*][*Bug*][*Fix*][*Observed as*][*Est. $d$*],
    table.hline(stroke: 0.5pt),
    [1],
    [Store to load reordering when arming `avail_event`],
    [Cloud Hypervisor \ #commit(
        "cloud-hypervisor/cloud-hypervisor",
        "72b736153e09e3546c6d76cacd200342a3636848",
        short: 8,
      ) (2021)],
    [deadlock],
    [2],

    [2],
    [`avail_event` armed from a fresh read of `avail.idx`, with no recheck],
    [rust-vmm `vm-virtio` \ #commit(
        "rust-vmm/vm-virtio",
        "6be66cd15bafbfdd27135cb4d90e80e32ee90535",
        short: 7,
      ) (2020)],
    [deadlock],
    [2],

    [3],
    [Load to load reordering between `avail.idx` and the ring entry],
    [Firecracker \ #commit(
        "firecracker-microvm/firecracker",
        "1782e9ce2c9d0c08d3b9aa29415c40381ab051bf",
      ) (2020)],
    [stale head or descriptor],
    [2],

    [4],
    [Kick discarded while the device is still activating],
    [Firecracker #commit(
        "firecracker-microvm/firecracker",
        "0899ee51538e2b486e8cb24f3c71ed5dc92518c8",
      ) (2026), \ rust-vmm `vhost` #commit(
        "rust-vmm/vhost",
        "8c00b8829f03efd952070961d0174672b9a000c2",
        short: 7,
      ) (2026)],
    [deadlock],
    [1],

    ..(
      [5],
      [Drain loop that never advances `next_avail`],
      [rust-vmm `vhost-device` \ #commit(
          "rust-vmm/vhost-device",
          "842abb0dff435bf2c0497f7a24e9f7e419c6098e",
          short: 7,
        ) (2026)],
      [livelock \ (not yet planted)],
      [1],
    ).map(c => text(fill: gray.darken(30%), c)),
    table.hline(),
  )),
  caption: [The bugs I found. Bugs 1 to 4 are planted in the model, and bug 5
    (in grey) is not yet. The depth $d$ is estimated by hand from each fix, and
    for the planted bugs is compared against the smallest PCT depth with a
    non-zero exact $p_b$.],
) <tab:bugs>

*Bug 1: missing full barrier when arming notifications.* Before waiting, the
device writes `avail_event` to ask for a kick on the next publish, then re-reads
`avail.idx` in case the driver published in between. The driver does the mirror
image: it writes `avail.idx`, then reads `avail_event` to decide whether to
kick. Each side writes one location and then reads the other, so a full barrier
is needed between the write and the read. Cloud Hypervisor used a release fence,
which does not order a store before a later load, and the fix replaced it with a
sequentially consistent one. If the device's re-read moves ahead of its write,
the driver can publish after the re-read but read the old `avail_event`, so
neither side acts and both end up waiting. I plant it as that reordering: the
device re-reads `avail.idx` before writing `avail_event`.

*Bug 2: arming from the wrong index.* Before the fix, rust-vmm armed
`avail_event` with a fresh read of `avail.idx` instead of `next_avail`, the
index up to which the device had actually processed the ring, and did not
re-read the ring afterwards. If the driver publishes between the device's check
of the ring and the read used to arm, the device arms past an entry it has not
processed and goes to sleep, while the driver's kick check sees an `avail_event`
that does not ask for a kick. The fix arms at `next_avail` and adds the re-read.
Unlike bugs 1 and 3, this is a race under sequential consistency, so planting it
needs no assumption about the memory model.

*Bug 3: missing acquire between the index and the ring.* Firecracker read
`avail.idx` and then the ring entry and descriptor it points to, with nothing
ordering the second read after the first. On a weakly ordered architecture such
as ARM the ring entry can be read first and be stale. I plant it as that
reordering: the device reads the ring slot before `avail.idx`, and uses it if
the index shows a new entry. The driver tags every descriptor with its request
number, so the device detects the stale read as an out of range head or a
descriptor carrying the wrong tag.

*Bug 4: notification lost during activation.* A guest may post buffers and kick
the device as soon as it sets `DRIVER_OK`, before the VMM has finished
activating the device. Firecracker drained such a kick as spurious, so the
buffers were never processed, and rust-vmm's `vhost-user-backend` lost kicks in
the same way through a race between registering the kick file descriptor and
enabling the queue. The two projects fixed it independently, about four months
apart. I plant it with one new effect that clears a pending notification without
blocking: the buggy device starts by clearing and then waiting, while the fixed
device clears and then polls `avail.idx`. Like bug 2, it is a race under
sequential consistency.

*Bug 5: livelock in the drain loop.* The `vhost-device-sound` event queue
handler never consumed descriptors, so after re-enabling notifications the
re-read always found pending entries and the loop never exited. This bug needs
no particular interleaving, so once planted it would serve as a control whose
$p_b$ is close to one. However, it is also the only one of the five that adds a
cycle to the state graph. A livelocked run cycles indefinitely without reaching
a terminal state, so the analysis in @sec:analytical never counts it as exposing
the bug, and the seeded runs would never end. I therefore leave it unplanted,
and every result in this report covers bugs 1 to 4 only. @sec:future describes
how the analysis could be extended to handle it.


== Building the Analytical Models <sec:analytical>

The exact probability $p_b$ that a single run exposes a bug is computed in one
of two ways, depending on whether the scheduler is one of the three Markovian
policies or PCT. Both are built on the same `step` function the seeded runs use.
I illustrate both methods with a simplified version of bug 4, keeping only the
steps that touch the device's pending notification flag. The driver kicks the
device and then waits for an interrupt, while the buggy device clears any
pending notification and then waits for a kick, serving the request once it is
woken. The driver's earlier steps (writing the descriptor, the ring and
`avail.idx`, and reading `avail_event`) never touch the flag, so they only delay
the kick and cannot change the outcome. If the kick lands before the clear, it
is discarded, and both sides wait forever.

=== Markovian Policies

Under a policy, the next step depends only on the current global state (and the
last task, for sticky), so a run is a walk on a Markov chain whose states are
the reachable global states. The harness builds this chain explicitly, with a
breadth first search from the initial state. For each state it asks the policy
for its distribution over the enabled tasks, clones the state once per task, and
steps the clone. Since states are hashable values (@sec:sans-io), every
successor is looked up in a hash table, and a state that has already been seen
is merged with its earlier copy instead of being explored again. Two transitions
into the same successor are merged by adding their probabilities. For sticky,
the key is the pair of the state and the task that took the last step, which at
most doubles the number of states, while the other policies leave the last task
out of the key. The search stops at the terminal states: a clean end, a
deadlock, or a fault.

Merging is what keeps the analysis tractable. The number of schedules grows
exponentially in the run length, but many schedules pass through the same global
state, so the graph stays small: at a queue size of 2 and 6 requests, the graphs
for bugs 1 to 4 have between 32,839 and 61,720 states, even though their longest
runs exceed 117 steps.

To solve the chain, let $h(s)$ be the probability that a run starting from state
$s$ ends in a state exposing the bug. In one step, the run moves to some
successor $t$ with probability $P(s -> t)$, and from there its chance is $h(t)$,
so

$
  h(s) = cases(
    1 & "if" s "exposes the bug",
    0 & "if" s "is any other terminal state",
    sum_t P(s -> t) dot h(t) & "otherwise",
  )
$

and $p_b = h(s_0)$, where $s_0$ is the initial state. This is the standard
absorption probability of an absorbing Markov chain @grinstead1997introduction.
It avoids summing over every path separately, since $h(t)$ is computed once and
shared by every path through $t$. @fig:markov solves the simplified bug 4 by
hand.

// AI Prompt:
// Please provide me with a figure of the simplified bug 4 Markov chain from
// the MarkovChain.vue slide component: the start state branches on the
// driver's kick and the device's clear with probability 1/2 each, one branch
// deadlocks and the other serves the request. Label each node with both
// tasks' next steps and the pending flag, label each edge with the task, its
// step and its probability, and write h under each node. Use fletcher.

#{
  // a state: both tasks' next steps, the pending flag, and h underneath
  let st(top, bot, hv) = box(width: 2.5cm, align(center, stack(
    spacing: 3pt,
    text(size: 0.7em, top),
    text(size: 0.75em, weight: "bold", bot),
    text(size: 0.75em, $h = #hv$),
  )))
  let lbl(body) = text(size: 0.7em, body)
  let bug = red.darken(20%)
  let ok = green.darken(30%)
  figure(
    kind: image,
    diagram(
      spacing: (1.6cm, 0.9cm),
      node-stroke: 0.6pt,
      node-shape: rect,
      node-corner-radius: 3pt,
      node(
        (0, 1),
        st([drv: kick · dev: clear], [pending = 0], $1 / 2$),
        name: <s0>,
        stroke: 1.2pt,
      ),
      node((1, 0), st([drv: wait · dev: clear], [pending = 1], $1$), name: <a>),
      node((1, 2), st([drv: kick · dev: wait], [pending = 0], $0$), name: <b>),
      node(
        (2, 0),
        st([both waiting], text(fill: bug)[deadlock], $1$),
        name: <bug>,
        stroke: bug,
      ),
      node((2, 2), st([drv: wait · dev: wake], [pending = 1], $0$), name: <c>),
      node(
        (3, 2),
        st([request served], text(fill: ok)[clean end], $0$),
        name: <ok>,
        stroke: ok,
      ),
      edge(<s0>, <a>, "-|>", lbl[$T_1$ kick, $1 / 2$], label-side: left),
      edge(<s0>, <b>, "-|>", lbl[$T_2$ clear, $1 / 2$], label-side: right),
      edge(<a>, <bug>, "-|>", lbl[$T_2$ clear, $1$], label-side: left),
      edge(<b>, <c>, "-|>", lbl[$T_1$ kick, $1$], label-side: right),
      edge(<c>, <ok>, "-|>", lbl[$T_2$ serve, $1$], label-side: right),
    ),
    caption: [The simplified bug 4 under the uniform policy, starting from the
      bold state. $T_1$ is the driver and $T_2$ the device. Solving backwards
      from the terminal states gives
      $h(s_0) = 1/2 dot 1 + 1/2 dot 0 = 1/2 = p_b$.],
  )
} <fig:markov>

The harness solves the recurrence in two steps. First, it searches backwards
from the bug states to find every state that can reach one, and sets $h = 0$ for
the rest. Second, if the remaining states form an acyclic graph, it visits them
in reverse topological order, using Kahn's algorithm run backwards from the bug
states. Each $h(t)$ on the right hand side is then final by the time $h(s)$ is
computed, so one pass over the edges gives the exact answer. The model's
progress counters (requests posted, served and reclaimed) only ever grow, so
every planted bug is solved this way. If a cycle remains, the harness falls back
to writing the recurrence for every remaining state at once as the linear system
$(I - Q) h = b$, where $Q$ holds the transitions between those states and $b$
the probability of stepping straight into a bug state, and solves it with
Gaussian elimination.

The same kind of backwards pass over the graph also yields two other quantities:
the longest run from $s_0$, which is the $k$ used for PCT (@sec:schedulers), and
the expected number of steps in a run, $T(s) = 1 +
sum_t P(s -> t) dot T(t)$ with $T = 0$ at terminal states.

=== PCT

PCT does not induce a Markov chain over global states (@sec:schedulers), but its
randomness is finite. A run is fully determined by its priority order, one of
$n!$, and its change points $k_1, dots, k_(d-1)$, each one of $k$ values, and
every one of these $n! dot k^(d - 1)$ combinations is equally likely. The
harness therefore runs the model once per combination, using the seeded runs'
PCT scheduler with its choices fixed rather than sampled, and

$ p_b = "runs that expose the bug" / (n! dot k^(d - 1)). $

@tab:pct-example does this for the simplified bug 4 with $n = 2$, $d = 2$ and
$k = 3$, the length of its longest run. When the driver starts with the higher
priority, it kicks first and the device then discards the kick, whatever the
change point. When the device starts with the higher priority, it clears before
the driver can kick. A change point only demotes a task that is about to wait
anyway, so it never changes the outcome. Three of the six runs deadlock, so
$p_b = 1 \/ 2$, the same as under the uniform policy. This bug only needs the
kick ordered before the clear, so it has depth 1, and $1 \/ 2$ is exactly PCT's
bound $1 \/ n$: the priority order alone decides the outcome.

#figure(
  text(size: 0.9em, table(
    columns: 4,
    align: (left, center, center, center),
    stroke: none,
    inset: (x: 6pt, y: 4pt),
    table.hline(),
    table.header[*On top first*][$k_1 = 1$][$k_1 = 2$][$k_1 = 3$],
    table.hline(stroke: 0.5pt),
    [$T_1$ (driver)],
    [kick, clear: *deadlock*],
    [kick, clear: *deadlock*],
    [kick, clear: *deadlock*],

    [$T_2$ (device)],
    [clear, kick, serve: ok],
    [clear, kick, serve: ok],
    [clear, kick, serve: ok],
    table.hline(),
  )),
  caption: [Every PCT run of the simplified bug 4 with $d = 2$ and $k = 3$. Each
    cell is one whole run with probability $1 \/ 6$, and three of them deadlock,
    so $p_b = 3 \/ 6 = 1 \/ 2$.],
) <tab:pct-example>

The cost is one full run per combination, and the number of combinations grows
by a factor of $k$ with each extra change point. For the real model, with $k$
between 117 and 294 depending on the configuration, $d = 2$ needs a few hundred
runs, $d = 3$ tens of thousands, and $d = 4$ at $k = 294$ about
$2 dot 294^3 approx 51$ million.

== Running the Simulation <sec:running>

=== Checking the Harness

Before running any experiments, I checked the harness's exact probabilities
against closed forms derived by hand for bug 4, which is simple enough to solve
on paper. The bug is exposed exactly when the driver's first five steps (write
the descriptor, the ring entry and `avail.idx`, read `avail_event`, and kick)
all happen before the device's first step, its clear. None of these steps block,
so both tasks stay enabled throughout, and each of the five scheduling decisions
must pick the driver. This gives

$
  p_b^"uniform" = (1/2)^5 = 1/32, quad
  p_b^"biased" (p) = p^5, quad
  p_b^"sticky" (s) = s^4 / 2, quad
  p_b^"PCT" (d) = 1/2 ((k - 4) / k)^(d - 1),
$

whatever the queue size and request count. Uniform and biased pick the driver
with probability $1 \/ 2$ and $p$ at each of the five decisions. Sticky picks
uniformly on the first step, since no task has run yet, and must then keep the
driver four times in a row. Under PCT, the driver must start with the higher
priority, which happens with probability $1 \/ 2$, and none of the $d - 1$
change points may land on steps 1 to 4, since that would demote the driver
before its kick. A change point at step 5 demotes it only after the kick, which
is harmless, and if the device starts with the higher priority it clears first
and no change point can undo that.

The harness's exact $p_b$ matched each of these closed forms to within
$10^(-12)$, for four combinations of queue size and request count, five values
each of $p$ and $s$ between 0.1 and 0.9, and PCT depths 1 to 4. The same values
appear in the full results: bug 4's $p_b$ under uniform is $1 \/ 32$ in every
configuration, biased(0.95) gives $0.95^5 approx 0.774$, sticky(0.8) gives
$0.8^4 \/ 2 = 0.2048$, and PCT at depth 1 gives exactly $1 \/ 2$ (@tab:results).

=== Experiments

The campaign consists of three experiments, each run over every planted bug and
written to its own CSV, with a manifest recording the commit and parameters
(@sec:determinism):

- *PCT bound:* exact PCT $p_b$ at every depth from 1 to 4, against the bound
  $1 \/ (n k^(d - 1))$, as the number of requests $r$ (and with it $k$) grows,
  from 1 to 14 requests at a queue size of 2, and from 1 to 12 at a queue size
  of 4.
- *Policies:* exact $p_b$ under uniform, and under biased($p$) and sticky($s$)
  for $p, s in {0.05, 0.10, dots, 0.95}$, at queue sizes 2 and 4 with 3, 6 and 9
  requests.
- *Validation:* seeded runs of every scheduler, compared against the exact
  $p_b$, described next.

=== Validating the Exact Probabilities

The validation experiment covers every combination of queue size 2 or 4, 3 or 6
requests, the four bugs, and nine schedulers: uniform, biased(0.25),
biased(0.75), sticky(0.25), sticky(0.8) and PCT at depths 1 to 4, for 144
combinations in total. For each, it runs consecutive seeds until 1000 runs have
exposed the bug, up to a cap of 200 million runs, and estimates
$hat(p)_b = 1000 \/ N$, where $N$ is the number of runs taken. Each run is
capped at $k$ steps, which never truncates a run, since $k$ is the longest
possible run. When the exact $p_b$ is zero, it instead runs one million seeds,
all of which must finish cleanly.

Running until a fixed number of failures $f$, rather than for a fixed number of
runs, gives every estimate roughly the same relative precision, whatever $p_b$
is. The number of runs $N$ needed for $f$ failures follows a negative binomial
distribution. It is the sum of $f$ independent Geometric($p_b$) variables, one
for the runs up to each failure, so by linearity of expectation and the
additivity of variance for independent variables
@harcholbalter2013performance[47--56],

$
  E[N] = f / p_b, quad "Var"(N) = (f (1 - p_b)) / p_b^2 .
$

The relative standard deviation of $N$ is therefore $sqrt("Var"(N)) \/ E[N] =
sqrt((1 - p_b) \/ f)$, and since $hat(p)_b = f \/ N$, the relative standard
error of $hat(p)_b$ is approximately the same,

$
  sigma_"rel" = sqrt((1 - p_b) / f) <= 1 / sqrt(1000) approx 3.2%,
$

which is largest for the smallest $p_b$ and falls to about 2.2% at $p_b = 0.5$.

This matters because the exact values span almost five orders of magnitude, from
$1.6 dot 10^(-5)$ to $0.5$. A fixed number of runs would give a very precise
estimate of the largest and almost no failures at all for the smallest.

12 of the 144 combinations have an exact $p_b$ of zero, all of them PCT at depth
1 on bugs 1 to 3, and none of their one million runs failed. For the other 132,
@tab:validation summarizes how far each estimate is from the exact value. Every
estimate is within 7.1% of the exact $p_b$, and the mean signed error is
$-0.3%$, so the estimates show no bias.

To judge whether errors of this size are expected, I scale each one by its
standard deviation, $z = (hat(p)_b - p_b) \/ (p_b sigma_"rel")$. The largest
error is bug 3 under sticky(0.8) at a queue size of 2 with 6 requests, where
$p_b = 0.03100$ and the 1000th failure came at run $N = 30129$, against an
expected $E[N] = 1000 \/ 0.03100 approx 32261$:

$
  hat(p)_b = 1000 / 30129 approx 0.03319, quad
  (hat(p)_b - p_b) / p_b approx 7.08%, \
  sigma_"rel" = sqrt((1 - 0.03100) / 1000) approx 3.11%, quad
  z approx 7.08 / 3.11 approx 2.27 .
$

Across all 132, this is the largest $|z|$, and 3 of 132 (2.3%) fall outside
$plus.minus 1.96$, against the 5% expected by chance. The expected largest
absolute value of 132 independent standard normal draws is about 2.8, so the
errors are consistent with correct sampling. The exact solver and the harness
therefore agree, and I use the exact values for every result that follows.

#figure(
  text(size: 0.9em, table(
    columns: 4,
    align: (left, right, right, right),
    stroke: none,
    inset: (x: 6pt, y: 4pt),
    table.hline(),
    table.header[*Scheduler*][*Combinations*][*Mean $|$error$|$*][*Max
    $|$error$|$*],
    table.hline(stroke: 0.5pt),
    [uniform], [16], [2.0%], [6.2%],
    [biased], [32], [2.4%], [5.6%],
    [sticky], [32], [3.6%], [7.1%],
    [PCT], [52], [2.0%], [6.4%],
    table.hline(stroke: 0.5pt),
    [all], [132], [2.5%], [7.1%],
    table.hline(),
  )),
  caption: [Relative error $|hat(p)_b - p_b| \/ p_b$ of the sampled estimate,
    over the 132 combinations with a non-zero exact $p_b$, with each estimate
    taken from seeded runs until 1000 failures.],
) <tab:validation>

= Results <sec:results>

All values in this section are exact, computed as described in @sec:analytical
from the campaign in @sec:running. The raw results are in the `data` directory
of this report's repository. @tab:results gives an overview at a queue size of 2
with 6 requests, a configuration large enough for every bug to show its typical
behaviour, with every state graph at or below 61,720 states.

#figure(
  text(size: 0.85em, table(
    columns: 10,
    align: (
      center,
      center,
      right,
      right,
      right,
      right,
      right,
      right,
      right,
      right,
    ),
    stroke: none,
    inset: (x: 4pt, y: 4pt),
    table.hline(),
    table.header(
      [*\#*],
      [*$d$*],
      [*States*],
      [*$k$*],
      [*Uniform*],
      [*Best biased*],
      [*Sticky(0.8)*],
      [*PCT($d$)*],
      [*Bound*],
      [*Ratio*],
    ),
    table.hline(stroke: 0.5pt),
    [1], [2], [32,839], [117], [0.101], [0.268 (0.80)], [0.133], [0.0214],
    [0.00427], [5],
    [2], [2], [39,547], [117], [0.156], [0.625 (0.90)], [0.214], [0.0427],
    [0.00427], [10],
    [3], [2], [61,720], [126], [0.0120], [0.0683 (0.80)], [0.0310], [0.00397],
    [0.00397], [1],
    [4], [1], [56,538], [118], [0.0313], [0.774 (0.95)], [0.205], [0.500],
    [0.500], [1],
    table.hline(),
  )),
  caption: [Exact $p_b$ of each scheduler at a queue size of 2 with 6 requests.
    $d$ is the bug's estimated depth, which is also the smallest depth at which
    PCT finds it, and PCT and the bound are both at that depth. Best biased
    gives the best $p$ from the sweep in parentheses. Ratio is PCT's exact $p_b$
    divided by its bound.],
) <tab:results>

== Which Scheduler Finds the Bugs Best?

Skewed schedules outperform uniform in every configuration. Over all 24
combinations of bug, queue size (2 or 4) and request count (3, 6 or 9), the best
biased($p$) finds the bug between 2.3 and 24.8 times as often as uniform, and it
is also better than the best sticky($s$) in every one of them. @fig:policy-sweep
shows the whole sweep for the configuration in @tab:results. Bug 4 illustrates
why. It needs the driver's first five steps to run before the device's first,
which biased($p$) achieves with probability $p^5$, so $p = 0.95$ gives 0.774
against uniform's $1 \/ 32$. Most of the other bugs have the same shape: a short
sequence of steps on one side has to fit between two steps of the other, and a
lopsided schedule makes long uninterrupted sequences far more likely, as in
@alg:conc-bug.

// AI Prompt:
// Please provide me with a figure of two log scale plots side by side, of the
// exact p_b against the biased parameter p and the sticky parameter s, one
// line per bug, at queue size 2 and 6 requests, read from data/policies.csv.
// Use lilaq.

#{
  let rows = csv("data/policies.csv", row-type: dictionary)
  let marks = ("o", "s", "^", "d")
  let sweep(policy, xlabel) = lq.diagram(
    width: 5.6cm,
    height: 4.6cm,
    yscale: "log",
    ylim: (1e-7, 1),
    xlabel: xlabel,
    ylabel: $p_b$,
    legend: (position: bottom + right),
    ..range(1, 5).map(b => {
      let pts = rows.filter(r => (
        r.number == str(b)
          and r.queue_size == "2"
          and r.requests == "6"
          and (r.policy == policy or r.policy == "uniform")
      ))
      let pts = pts.sorted(key: r => float(r.param))
      lq.plot(
        pts.map(r => float(r.param)),
        pts.map(r => float(r.p_b)),
        mark: marks.at(b - 1),
        mark-size: 3pt,
        label: [Bug #b],
      )
    }),
  )
  figure(
    grid(
      columns: 2,
      column-gutter: 1.2em,
      sweep("biased", [biased $p$ (driver's share)]),
      sweep("sticky", [sticky $s$ (chance to stay)]),
    ),
    caption: [Exact $p_b$ under biased($p$) and sticky($s$) at a queue size of 2
      with 6 requests, for $p, s in {0.05, 0.10, dots, 0.95}$. Both equal
      uniform at $0.5$.],
  )
} <fig:policy-sweep>

However, the direction of the skew matters. In 18 of the 24 combinations the
best $p$ is between 0.8 and 0.95, favouring the driver. In the other 6 it is
between 0.25 and 0.35, favouring the device: bugs 1 and 2 at a queue size of 4
with 3 requests, and bug 3 at a queue size of 4 with any request count or at a
queue size of 2 with 3 requests. Biasing the wrong way is far worse than not
biasing at all: at a queue size of 4 with 3 requests, biased(0.95) finds bug 1
with probability $5.3 dot 10^(-12)$, against uniform's $7.8 dot 10^(-3)$.
Without knowing which side a bug needs to run ahead, a tester cannot pick $p$
safely.

Sticky is the safer choice. It favours neither side, only longer runs of
whichever side is already running, and in every combination its best $s$ lies
between 0.75 and 0.95. Sticky(0.8) beats uniform in all 24, by 1.2 to 6.6 times,
and its worst cases are all at small $s$, where the scheduler switches almost
every step.

PCT, even at a bug's own depth, mostly loses to uniform. It wins in only 11 of
the 24 combinations: all 6 for bug 4, where it finds the bug in half of all runs
(16 times as often as uniform), 3 for bug 3, and one each for bugs 1 and 2, both
at a queue size of 4 with 3 requests. In the rest, uniform wins by up to 8
times. The difference lies in how each scheduler scales with run length. PCT at
depth $d$ has $d - 1$ preemptions to spend per run, however long the run is,
while a random scheduler can switch at every step, and so gets roughly a fresh
chance at each request. Under uniform, bug 1 goes from 0.031 at 3 requests to
0.101 at 6 and 0.170 at 9, while PCT at depth 2 only goes from 0.017 to 0.021
and 0.023. For bug 3 at a queue size of 2, PCT at depth 2 becomes less effective
as runs get longer, since its single change point has to land on one specific
step out of $k$.

== How Loose Is PCT's Bound?

Every ratio between PCT's exact $p_b$ and its bound is a whole number
(@tab:results). With two threads, $n! = n$, so each of PCT's $n k^(d - 1)$
equally likely choices of priority order and change points has probability
exactly equal to the bound $1 \/ (n k^(d - 1))$. The ratio is therefore the
number of those choices that expose the bug, and the bound is the worst case in
which only one of them does.

At a bug's own depth, the bound is reasonably close. Bugs 3 and 4 at a queue
size of 2 meet the bound exactly at every request count: there is a single
winning choice. Bug 3 at a queue size of 4 has at most 3. For bugs 1 and 2 the
number of winning choices grows by one and two per request respectively, from 1
and 2 at 2 requests to 13 and 26 at 14. At the right depth, PCT's bound is
therefore never more than 26 times too low in any configuration I ran.

Overshooting the depth, however, makes the bound far looser. Adding a change
point divides the bound by $k$, but barely changes the true $p_b$: it rises a
little for bugs 1 to 3, which gain another chance to preempt, and falls a little
for bug 4, whose kick can now be preempted (@fig:looseness a). The ratio
therefore grows by about $k$ with each extra change point. Overshooting by a
single depth already puts the bound 114 to 1,763 times below the true value at
$k approx 120$, and at depth 4 it is between 42 thousand and 1.5 million times
too low. Since $k$ grows with the length of a run, so does the gap.
@fig:looseness b shows it at depth 4 as the request count grows, reaching 18.8
million for bug 4 at 14 requests ($k = 270$).

// AI Prompt:
// Please provide me with a figure of two log scale plots side by side, read
// from data/pct_bound_q2.csv: (a) the ratio of PCT's exact p_b to its bound
// against the depth d at 6 requests, and (b) the same ratio at depth 4 against
// the run length k, one line per bug. Use lilaq.

#{
  let rows = csv("data/pct_bound_q2.csv", row-type: dictionary).filter(r => (
    float(r.p_b) > 0
  ))
  let marks = ("o", "s", "^", "d")
  let panel(xlabel, xscale, pick, x, legend) = lq.diagram(
    width: 5.6cm,
    height: 4.6cm,
    yscale: "log",
    xscale: xscale,
    xlabel: xlabel,
    ylabel: [exact $p_b$ / bound],
    legend: legend,
    ..range(1, 5).map(b => {
      let pts = rows.filter(r => r.number == str(b) and pick(r))
      lq.plot(
        pts.map(x),
        pts.map(r => float(r.ratio)),
        mark: marks.at(b - 1),
        mark-size: 3pt,
        label: [Bug #b],
      )
    }),
  )
  figure(
    grid(
      columns: 2,
      column-gutter: 1.2em,
      panel(
        [(a) PCT depth $d$, at 6 requests],
        "linear",
        r => r.requests == "6",
        r => int(r.depth),
        (position: top + left),
      ),
      panel(
        [(b) run length $k$, at $d = 4$],
        "linear",
        r => r.depth == "4",
        r => int(r.k),
        none,
      ),
    ),
    caption: [How far PCT's exact $p_b$ is above its bound $1 \/ (n k^(d - 1))$,
      at a queue size of 2. A ratio of 1 means the bound is exact. Both panels
      share the legend in (a).],
  )
} <fig:looseness>

In practice, this makes the bound hard to use. It is only informative at a bug's
exact depth, and that depth is not known in advance. Choosing $d$ too low gives
$p_b = 0$ (PCT at depth 1 never finds bugs 1 to 3), while choosing it too high
gives a slightly better $p_b$ and a bound that says almost nothing about how
many runs are needed. Since #cite(
  <lu2008learning>,
  form: "author",
) found that most real bugs need at most four ordered accesses, a depth of 2 or
3 is a reasonable choice, and that is already enough to overshoot the planted
depth 1 bug by a factor of $k$.

= Limitations <sec:limitations>

Every result in this report is exact, but only for the model. The choices that
keep the model small enough to solve exactly also limit how far the results
carry over to real virtqueues.

The first limitation is sequentially consistent memory. The harness performs one
access at a time, in the order the scheduler picks, so every execution is an
interleaving. The two weak memory bugs (bugs 1 and 3) are planted as the one
reordering each missing barrier allows, which I chose by hand from the fix. A
real weakly ordered processor such as ARM allows other reorderings too, and a
bug that needs one of those cannot appear in the model. PCT's depth and bound
are also defined over interleavings, so the bound comparison inherits the same
restriction. #cite(
  <gao2023probabilistic>,
  form: "author",
) extend PCT to weak memory models, and their approach could lift this
restriction.

The instances are also small. The campaign covers queue sizes of 2 and 4, and at
most 14 requests. The largest state graphs already have about 5.8 million states
and the full campaign needs around 32 GB of memory, so larger queues and longer
runs are out of reach of exact enumeration. The trends in @sec:results are
smooth in the request count, which suggests they extend to larger instances, but
I have not verified this.

Runs are bounded. A real device loops forever, while each run here ends after a
fixed number of requests. Bounding the runs is what makes $p_b$ and PCT's $k$
well defined, but it also unrolls the device's endless loop into a finite,
acyclic graph, so behaviour that depends on cycles in the real system is out of
scope. This is why bug 5, a livelock, is listed in @tab:bugs but not yet
planted: a run that livelocks never reaches a terminal state, and so never
counts as exposing the bug.

The ring indices also never wrap. They are 16 bit counters that start at 0, and
with at most 14 requests they never come near wrapping around at $2^16$. Bugs
that only show at the wrap, such as an index compared without wrapping
arithmetic, cannot be found.

The bugs are planted in a model. Each one is my reading of a real fix, written
into a model of the protocol, not the original code running in its VMM. The
results describe how hard each bug's _shape_ is to hit, assuming the model
captures it faithfully. The real code also has far more steps between the
accesses that matter, which would raise $k$, and so lower PCT's bound, without
necessarily changing which interleavings expose the bug. Some modelling choices
are also coarser than hardware, such as reading and writing a whole descriptor
in one step (@sec:sans-io).

The model covers only part of the specification: one split virtqueue, with its
notifications and event index suppression, between exactly one driver and one
device. It leaves out the packed virtqueue, multiple queues, feature negotiation
and device reset, and any bug that needs a third party, such as the `vhost`
version of bug 4, which races registering the kick file descriptor against
enabling the queue and needs a third task to express (@sec:learning).

Finally, I compare only four schedulers, with biased and sticky swept over a
single parameter. Other strategies, such as preemption bounded search or
coverage guided schedulers, are not covered. The estimated depth of each bug was
also chosen by hand from its fix. It agrees with the smallest depth at which
PCT's exact $p_b$ is non-zero for every planted bug, but that only confirms the
estimate within the model.

= Future Work <sec:future>

== Livelock

Supporting bug 5 requires runs that can cycle. The state graph is then no longer
acyclic, and a livelocked run cycles indefinitely without reaching a terminal
state. I plan to find the graph's strongly connected components with Tarjan's
algorithm, which runs in linear time. A _closed_ component, one that no edge
leaves, traps every run that enters it, so if it completes no request it is a
livelock, and it can be collapsed into a single terminal bug state. This removes
those cycles, and the backwards pass of @sec:analytical then runs as before. Any
cycles a run can still leave would need the linear solve, which the harness
already falls back to. The seeded runs would validate the result as before, with
a cap on run length to terminate livelocked runs.

== Index Wrap

Since the indices only matter modulo $2^16$, a queue that has already completed
65,533 requests and is idle is a legal starting state. Starting every index
(`avail.idx`, `used.idx`, both event fields and both sides' private copies) at
an offset such as 65,533 means a run of only 6 requests crosses the wrap, with
the same number of steps and the same number of states, since the offset only
relabels them. Sweeping the offset moves the wrap to every point in a run. The
correct protocol must give the same $p_b$ at every offset, which also serves as
a check of the model, and a planted wrap bug, such as an index compared with a
plain comparison instead of wrapping arithmetic, would then have an exact $p_b$
like the other bugs.

= Conclusion <sec:conclusion>

I planted four real virtqueue bugs into a sans-IO model of a split virtqueue and
computed, exactly, the probability that a single run of each scheduler exposes
each bug. Seeded runs of the same harness agreed with every exact value to
within sampling error, so the answers to both research questions rest on exact
probabilities rather than estimates.

*Which scheduling algorithm exposes each bug with the highest probability in a
single run, and does the answer depend on the bug or the configuration?*

A skewed random schedule finds every bug best, but which way to skew depends on
both the bug and the configuration. The best biased($p$) beat uniform in all 24
combinations, by 2.3 to 24.8 times, but the best $p$ favoured the driver in 18
of them and the device in the other 6, and biasing the wrong way can make a bug
almost impossible to find. Sticky($s$) needs no such knowledge. Sticky(0.8) beat
uniform in every combination, by 1.2 to 6.6 times, which makes it the better
default when the bug is unknown. PCT, even at a bug's own depth, beat uniform in
only 11 of the 24 combinations, mostly for the depth 1 bug. Its $d - 1$
preemptions are fixed however long a run is, while a random scheduler gets a
fresh chance at every step.

*PCT guarantees a lower bound on that probability. How far is the true
probability above the bound, and what makes it loose?*

At a bug's own depth, not far. With two threads, the ratio between PCT's exact
$p_b$ and its bound counts the priority orders and change points that expose the
bug, and it was never more than 26 in any configuration I ran, and exactly 1 for
bugs 3 and 4 at a queue size of 2. The looseness comes from the depth. Each
change point beyond the bug's depth divides the bound by $k$ while barely
changing $p_b$, so one extra depth already puts the bound 114 to 1,763 times too
low, and at depth 4 the gap reaches 18.8 million. Since a tester does not know a
bug's depth in advance, and must therefore pick $d$ high enough to be safe, in
practice the bound says little about how many runs a bug needs.

These results hold for the model, within the limits in @sec:limitations. Two
extensions in @sec:future, detecting livelocks and starting runs near the index
wrap, would let the same exact analysis cover the two kinds of bugs it currently
cannot express.

#bibliography(
  "references.bib",
  title: "References",
  style: "mla",
  full: false,
)

#show: appendix

= Links <sec:links>

The code, results and slides behind this report are public:

#let repo(path) = link("https://github.com/" + path, raw("github.com/" + path))

#table(
  columns: 2,
  stroke: none,
  inset: (x: 5pt, y: 4pt),
  table.hline(),
  table.header[*Resource*][*Location*],
  table.hline(stroke: 0.5pt),
  [Harness],
  [#repo("jdeinum/virtio")],
  [Presentation], repo("jdeinum/641_virtqueue_testing_presentation"),
  [Report],
  [#repo("jdeinum/641_project_report")],
  table.hline(),
)


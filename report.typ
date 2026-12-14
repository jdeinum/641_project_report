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

Concurrent programs have been notoriously difficult to debug due to the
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

To hit the bug, thread 1 must be scheduled 10 times in a row, and assuming both
threads are able to make progress the entire time, and the scheduler schedules
each thread with probability $p = 1/2$, this probability is $approx
1/2^10$, making it extremely unlikely to hit consistently. The ordering in which
threads are chosen to run are decided by a _scheduling_ policy. At each instant,
the scheduler should pick an enabled thread to run (having none means either the
program has completed or deadlock). @fig:sched-tree shows the example of the
simplified view of the scheduler at two adjacent scheduling steps $s$ and
$s + 1$:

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
communicating over shared memory. Devices communiting with their respective
Drivers fit this model well, and also have the benefit of being notiriously
difficult to debug. I decided to use a _paravirtualized_ device, which is a
device used in virtual machines to replace real physical hardware for
performance benefits. The specific device I chose is a virtqueue, which follows
the Virtio specification. The benefit of using this device is that it's
communication patterns, and thus state transitions are well defined under the
spec. @fig:virtqueue shows a simplified example of a virtqueue, consisting of
(a) a descriptor table containing buffers the device/driver read and write, (b)
the available ring, which the driver posts chains to for the device to analyze
at a future point in time, (c) the used ring, which the device posts chains to
for the driver to process at a later point in time, and (d), the notification
mechanisms the driver and device use to notify eachother of events.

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

Second, Devices can communicate with their respective drivers for an arbitrary
amount of time. If we adopted this characterisic, the tree would be extremely
deep as it would only revisited earlier states once the available and used
indexes have wrapped around their boundary at 2^16. To address this, I limit the
number of _lifecycles_ for the model, which specifies the number of chains
posted by the driver, handled by the device, and then reclaimed by the driver.
By doing so, we cap the depth of our model and make analytical models to be
tractable by hand.

Finally, we limit ourselves to only several scheduling algorithms to analyze.
The algorithms I chose are:

1. Random Walk
3. Probabilistic Concurrency Testing (See @sec:pct)

= Goal / Problem Section

The goal of my project is as follows:

Given a set of hand planted real world bugs in our simplified model, determine
which of the scheduling algorithms are the best at finding these bugs.
Additionally, if any of the algorithms provide a lower bound, determine how
loose the lower bound is.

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
`vhost` version of bug 4, which needs a third task.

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
keep sequential consistency and plant the two weak memory bugs (bugs 1 and 3) as
explicit reorderings in the model. The bound is also only a lower bound, and how
far the true probability is above it for the planted bugs is one of the
questions I answer.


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

=== Controlling Non-determinism <sec:determinism>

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
      ), \ rust-vmm `vhost` #commit(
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
enabling the queue. The two projects fixed it independently, five months apart.
I plant it with one new effect that clears a pending notification without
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


== Building the Analytical Models

How I computed the exact probability for each bug by hand.

== Running the Simulation

= Results

Which methods were the best at finding bugs for virtqueues? For PCT, how tight
was the lower bound to the exact probability of finding the bug?

= Limitations

Sequential consistency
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


#import "@preview/lovelace:0.3.1": *
#import "@preview/fletcher:0.5.8" as fletcher: diagram, edge, node
#set heading(numbering: "1.")
#show link: it => underline(text(fill: blue.darken(20%), it))

// A clickable short commit hash, linking to the commit on GitHub
#let commit(repo, sha, short: 9) = link(
  "https://github.com/" + repo + "/commit/" + sha,
  raw(sha.slice(0, short)),
)
#let gh(repo, body) = link("https://github.com/" + repo, body)

= Report

== Problem Context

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
  caption: [A simple concurrency bug. Initially $C = 1$;],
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

#pagebreak()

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
  let cw = 1.45cm // cell width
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

== Goal / Problem Section

The goal of my project is as follows:

Given a set of hand planted real world bugs in our simplified model, determine
which of the scheduling algorithms are the best at finding these bugs.
Additionally, if any of the algorithms provide a lower bound, determine how
loose the lower bound is.

== Prior Work

=== Learning from Mistakes <sec:learning>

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

=== CHESS <sec:chess>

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

=== PCT <sec:pct>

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
  execution reaches step $k_i$, lower the running thread's priority to $i$.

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


== Methodology

How do I plan to reach my goal? What is my approach? What did I deliberately
leave out of scope? Which strategies did I choose and why?

=== Building The Simulation

==== Sans IO State Machine <sec:sans-io>

Why did I choose this approach?

==== System Invariants

How do we detect faults?

==== Schedulers

How are schedulers defined?

==== Controlling Non-determinism

How do we ensure runs are repeatable?


=== Finding the Bugs to Plant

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
descriptor or an out of range head). @tab:bugs summarizes the 5 bugs I found
included their estimated depth. The bugs themselves are analyzed below.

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

    [5],
    [Drain loop that never advances `next_avail`],
    [rust-vmm `vhost-device` \ #commit(
        "rust-vmm/vhost-device",
        "842abb0dff435bf2c0497f7a24e9f7e419c6098e",
        short: 7,
      ) (2026)],
    [livelock],
    [1],
    table.hline(),
  )),
  caption: [The planted bugs. The depth $d$ is estimated by hand from each fix,
    and compared against the smallest PCT depth with a non-zero exact $p_b$.],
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
no particular interleaving, so it serves as a control whose $p_b$ is close to
one, and it is the only planted bug that adds a cycle to the state graph, which
exercises the linear solve rather than the acyclic one.


=== Building the Analytical Models

How I computed the exact probability for each bug by hand.

=== Running the Simulation

== Results

Which methods were the best at finding bugs for virtqueues? For PCT, how tight
was the lower bound to the exact probability of finding the bug?

== Limitations

Sequential consistency
#bibliography(
  "references.bib",
  title: "References",
  style: "mla",
  full: false,
)

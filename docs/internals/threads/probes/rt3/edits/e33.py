from ed import Doc
d = Doc('SMART-RUNTIME.md')
d.rep("""const p = params.*                                       // plain: captured by copy (a *const Params would be LOCAL)
{
    var claim = device_module.claimTiles(node.*.device.?, copied.?, maskOf(image), area)   // claims on this thread; its deinit settles
    task.parallel_for(claim.jobs(), |job| {              // job: *TileJob, one distinct job a run
        var pool = scratch.local()                       // the worker's own scratch
        filterInto(job, p, margin, locked, pool)         // job.source, job.mask: immutable views; job.pixels: unique for the claim
    })
}
device_module.destroy(copied.?)
```""",
"""const p = params.*                                       // plain: captured by copy (a *const Params would be LOCAL)
var claim = device_module.claimTiles(node.*.device.?, copied.?, maskOf(image), area)   // claims on this thread
task.parallel_for(claim.jobs(), |job| {                  // job: *TileJob, one distinct job a run
    var pool = scratch.local()                           // the worker's own scratch
    filterInto(job, p, margin, locked, pool)             // job.source, job.mask: immutable views; job.pixels: unique for the claim
})
claim.deinit()                                           // settles; an explicit deinit moves the binding (SMART-LANG 4.2), so nothing drops it twice
device_module.destroy(copied.?)
```""")
d.save()

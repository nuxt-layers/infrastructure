# Import only unchanged candidates from the exact reviewed pre-repair generation.
# This is a bounded migration, not a general cache trust mechanism.
function Import-DesktopAdministrationRepair {
    param([string]$PriorPlan,[string]$Generation,[string]$Revision)
    $priorRevision='a4f80b1194e3b23ca44091fd372653ad629c7889'
    $root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    $priorDirectory=Join-Path (Get-DesktopInfrastructureRoot) "dependencies/install-$priorRevision"
    $expected=Join-Path $priorDirectory 'prepared.json'
    if ((Resolve-Path -LiteralPath $PriorPlan).Path -cne (Resolve-Path -LiteralPath $expected).Path) { throw 'Use the original administration repair baseline plan.' }
    git -C $root merge-base --is-ancestor $priorRevision $Revision
    $allowed=@('desktop/security/Dockerfile.pgadmin','desktop/security/Dockerfile.valkey-admin','desktop/security/Dockerfile.temporal-ui','scripts/desktop-provider-security.ps1','scripts/build-desktop-provider-images.ps1','scripts/install-infrastructure.ps1','scripts/assess-desktop-security.ps1','scripts/desktop-administration-repair.ps1','docs/INFRASTRUCTURE-LIFECYCLE.md',
        # Runtime routing, verification and retirement only; no image build input.
        'desktop/administration/routes.yaml','desktop/administration/verify-consumer-network.ps1','desktop/compose.administration.yaml','scripts/verify-desktop-administration.ps1','scripts/retire-desktop-installation.ps1')
    $changed=@(git -C $root diff --name-only $priorRevision $Revision)
    if (-not $changed.Count -or @($changed | Where-Object { $_ -cnotin $allowed }).Count) { throw 'Unrelated source changes invalidate this targeted repair. Use a new reviewed preparation.' }
    foreach ($path in $allowed[0..2]) { if ($path -cnotin $changed) { throw "Missing administration repair recipe: $path" } }
    # All other provider build selections and invocations must remain unchanged.
    $oldProviderScript=(git -C $root show "$($priorRevision):scripts/desktop-provider-security.ps1" | Out-String).Trim()
    $expectedProviderScript=$oldProviderScript.Replace("PGADMIN_IMAGE='alpine'","PGADMIN_IMAGE='pgadmin'").Replace("TEMPORAL_UI_IMAGE='alpine'","TEMPORAL_UI_IMAGE='temporal-ui'").Replace("VALKEY_ADMIN_IMAGE='debian'","VALKEY_ADMIN_IMAGE='valkey-admin'")
    $currentProviderScript=(Get-Content -LiteralPath (Join-Path $root 'scripts/desktop-provider-security.ps1') -Raw).Trim()
    if ($expectedProviderScript -cne $currentProviderScript.Replace("`r`n","`n")) {
        # Git and the local checkout may use different line endings.
        if (($expectedProviderScript -replace '\r\n',"`n") -cne ($currentProviderScript -replace '\r\n',"`n")) { throw 'Provider build selection changed beyond this repair.' }
    }
    $oldBuild=(git -C $root show "$($priorRevision):scripts/build-desktop-provider-images.ps1" | Out-String).Trim()
    $expectedBuild=$oldBuild.Replace("@('alpine','debian','amazon','gosu','docker-cli')","@('alpine','debian','amazon','gosu','docker-cli','pgadmin','temporal-ui','valkey-admin')").Replace("@('gosu','coredns','docker-cli')","@('gosu','coredns','docker-cli','temporal-ui')")
    $actualBuild=(Get-Content -LiteralPath (Join-Path $root 'scripts/build-desktop-provider-images.ps1') -Raw).Trim()
    if (($expectedBuild -replace '\r\n',"`n") -cne ($actualBuild -replace '\r\n',"`n")) { throw 'Provider build invocation changed beyond this repair.' }
    $oldCandidates=@(git -C $root show "$($priorRevision):scripts/install-infrastructure.ps1" | Where-Object { $_ -match '^\s*Invoke-DesktopCandidateBuild ' })
    $newCandidates=@(Get-Content -LiteralPath (Join-Path $root 'scripts/install-infrastructure.ps1') | Where-Object { $_ -match '^\s*Invoke-DesktopCandidateBuild ' })
    if (Compare-Object $oldCandidates $newCandidates -CaseSensitive) { throw 'Platform candidate build invocations changed.' }
    foreach ($path in @($priorDirectory,$Generation)) { for ($parent=Get-Item -LiteralPath $path; $parent; $parent=$parent.Parent) { if ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Repair generation contains a reparse point.' } } }
    $guard=[IO.File]::Open((Join-Path $priorDirectory 'lifecycle.lock'),'OpenOrCreate','ReadWrite','None')
    try {
        $prior=Get-Content -LiteralPath $expected -Raw | ConvertFrom-Json -AsHashtable
        if ($prior.schemaVersion -ne 1 -or $prior.revision -cne $priorRevision -or
            $prior.lockHash -ne (Get-FileHash -LiteralPath $prior.imageLock -Algorithm SHA256).Hash -or
            $prior.runtimeLockHash -ne (Get-FileHash -LiteralPath $prior.runtimeLock -Algorithm SHA256).Hash) { throw 'Original prepared plan integrity mismatch.' }
        $providers=Get-PreparedProviderReferences $prior
        $source=Get-Content -LiteralPath $prior.imageLock -Raw | ConvertFrom-Json -AsHashtable
        $reviewed=Get-Content -LiteralPath (Join-Path $root 'desktop/images.sources.json') -Raw | ConvertFrom-Json -AsHashtable
        foreach ($key in $reviewed.Keys) {
            if ($key -eq 'JENA_SHA512') { if ($source[$key] -ne $reviewed[$key]) { throw 'Original Jena lock mismatch.' } }
            elseif ($source[$key] -notmatch '@sha256:[a-f0-9]{64}$' -or ($source[$key] -split '@')[0] -cne $reviewed[$key]) { throw "Original source selection differs: $key" }
        }
        if ((Get-FileHash -LiteralPath $prior.jenaArchive -Algorithm SHA512).Hash -ne $reviewed.JENA_SHA512 -or $prior.pgBackRestVersion -cne '2.60.1-1.pgdg12+1') { throw 'Original dependency input mismatch.' }
        $inputs=Join-Path $Generation 'inputs'
        $null=New-Item -ItemType Directory -Force -Path $inputs
        foreach ($pair in @(@{source=$prior.imageLock;name='images.lock.json';hash=$prior.lockHash;algorithm='SHA256'},@{source=$prior.jenaArchive;name='apache-jena-6.3.0.tar.gz';hash=$reviewed.JENA_SHA512;algorithm='SHA512'})) {
            $dest=Join-Path $inputs $pair.name
            if (-not (Test-Path -LiteralPath $dest)) { Copy-Item -LiteralPath $pair.source -Destination "$dest.next"; [IO.File]::Move("$dest.next",$dest,$true) }
            if ((Get-FileHash -LiteralPath $dest -Algorithm $pair.algorithm).Hash -ne $pair.hash) { throw "Existing repair input differs: $dest" }
        }
        # Bind the imported checkpoints to the new generation's exact original inputs.
        $inputRecord=Join-Path $Generation 'preparation-inputs.json'
        $inputValues=@{revision=$Revision;sourceLockHash=$prior.lockHash;pgBackRestVersion=$prior.pgBackRestVersion;jenaHash=(Get-FileHash -LiteralPath (Join-Path $inputs 'apache-jena-6.3.0.tar.gz') -Algorithm SHA512).Hash}
        if (Test-Path -LiteralPath $inputRecord) {
            $existingInput=Get-Content -LiteralPath $inputRecord -Raw | ConvertFrom-Json -AsHashtable
            foreach ($key in $inputValues.Keys) { if ($existingInput[$key] -cne $inputValues[$key]) { throw "Repair input checkpoint differs: $key" } }
        } else {
            if (@(Get-ChildItem -LiteralPath $Generation -Filter '*.completed.json').Count -or (Test-Path -LiteralPath (Join-Path $Generation 'runtime-images.lock.json'))) { throw 'Existing checkpoints lack their original input record.' }
            $inputValues | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath "$inputRecord.next" -Encoding utf8
            [IO.File]::Move("$inputRecord.next",$inputRecord,$true)
        }
        $candidates=[ordered]@{
            postgresBase='nuxt-layers/postgres-base';application='nuxt-layers/postgres-extended';applicationBackup='nuxt-layers/desktop-app-backrest';temporalBackup='nuxt-layers/desktop-temporal-backrest';coolify='nuxt-layers/desktop-coolify';management='nuxt-layers/desktop-management';ontology='nuxt-layers/desktop-ontology'
        }
        $affected=@('provider-PGADMIN_IMAGE','provider-VALKEY_ADMIN_IMAGE','provider-TEMPORAL_UI_IMAGE')
        foreach ($name in $providers.Keys) {
            if ($name -cnotin $affected) { $candidates[$name]='nuxt-layers/desktop-provider-'+$name.Substring(9).ToLowerInvariant().Replace('_','-') }
        }
        foreach ($name in $candidates.Keys) {
            $id=if ($name.StartsWith('provider-')) { $providers[$name] } else { $prior.images[$name] }
            if ($id -notmatch '^sha256:[a-f0-9]{64}$' -or (Get-LocalInfrastructureImageId $id) -cne $id) { throw "Original image unavailable: $name" }
            $metadata=Join-Path $priorDirectory "$name.build.json"
            $old=Get-Content -LiteralPath (Join-Path $priorDirectory "$name.completed.json") -Raw | ConvertFrom-Json -AsHashtable
            $hash=(Get-FileHash -LiteralPath $metadata -Algorithm SHA256).Hash
            $oldMeta=Get-Content -LiteralPath $metadata -Raw | ConvertFrom-Json -AsHashtable
            if ($old.imageId -cne $id -or $old.metadataHash -ne $hash -or $prior.buildEvidence[$name] -ne $hash -or $oldMeta['containerimage.digest'] -cne $id) { throw "Original build evidence differs: $name" }
            $tag="$($candidates[$name]):clean-$Revision"
            $record=Join-Path $Generation "$name.completed.json"
            $newMetadata=Join-Path $Generation "$name.build.json"
            if (Test-Path -LiteralPath $record) {
                $existing=Get-Content -LiteralPath $record -Raw | ConvertFrom-Json -AsHashtable
                if ($existing.imageId -cne $id -or $existing.tag -cne $tag -or $existing.metadataHash -ne $hash -or (Get-FileHash -LiteralPath $newMetadata -Algorithm SHA256).Hash -ne $hash -or (Get-LocalInfrastructureImageId $tag) -cne $id) { throw "Repair checkpoint differs: $name" }
                continue
            }
            if (Test-Path -LiteralPath $newMetadata) {
                if ((Get-FileHash -LiteralPath $newMetadata -Algorithm SHA256).Hash -ne $hash) { throw "Repair metadata differs: $name" }
            } else { Copy-Item -LiteralPath $metadata -Destination "$newMetadata.next"; [IO.File]::Move("$newMetadata.next",$newMetadata,$true) }
            docker image tag $id $tag
            if ((Get-LocalInfrastructureImageId $tag) -cne $id) { throw "Repair tag identity mismatch: $name" }
            @{tag=$tag;imageId=$id;metadataHash=$hash;reusedFrom=$priorRevision;priorPlanHash=(Get-FileHash -LiteralPath $expected -Algorithm SHA256).Hash} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath "$record.next" -Encoding utf8
            [IO.File]::Move("$record.next",$record,$true)
            Write-Host "Reused exact prepared image: $name"
        }
        # Retain the two completed administration builds from the interrupted repair.
        # They are not assessed yet; only their build checkpoints may be imported.
        $partialRevision='a70cc3096cd09b7c67fe492af4fd79764bfbe895'
        $partialDirectory=Join-Path (Get-DesktopInfrastructureRoot) "dependencies/install-$partialRevision"
        if ($Revision -cne $partialRevision -and (Test-Path -LiteralPath $partialDirectory)) {
            git -C $root merge-base --is-ancestor $partialRevision $Revision
            $partialChanges=@(git -C $root diff --name-only $partialRevision $Revision)
            if (@($partialChanges | Where-Object { $_ -cnotin @('desktop/security/Dockerfile.valkey-admin','scripts/desktop-administration-repair.ps1','docs/INFRASTRUCTURE-LIFECYCLE.md','desktop/administration/routes.yaml','desktop/administration/verify-consumer-network.ps1','desktop/compose.administration.yaml','scripts/verify-desktop-administration.ps1','scripts/retire-desktop-installation.ps1') }).Count) { throw 'Unrelated changes invalidate interrupted administration build reuse.' }
            for ($parent=Get-Item -LiteralPath $partialDirectory; $parent; $parent=$parent.Parent) { if ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Interrupted repair contains a reparse point.' } }
            $partialGuard=[IO.File]::Open((Join-Path $partialDirectory 'lifecycle.lock'),'OpenOrCreate','ReadWrite','None')
            try {
                $partialInputPath=Join-Path $partialDirectory 'preparation-inputs.json'
                if (Test-Path -LiteralPath $partialInputPath) {
                    $partialInputs=Get-Content -LiteralPath $partialInputPath -Raw | ConvertFrom-Json -AsHashtable
                    if ($partialInputs.revision -cne $partialRevision -or $partialInputs.sourceLockHash -cne $inputValues.sourceLockHash -or $partialInputs.pgBackRestVersion -cne $inputValues.pgBackRestVersion -or $partialInputs.jenaHash -cne $inputValues.jenaHash -or (Get-FileHash -LiteralPath (Join-Path $partialDirectory 'inputs/images.lock.json') -Algorithm SHA256).Hash -ne $inputValues.sourceLockHash) { throw 'Interrupted repair inputs differ.' }
                    foreach ($role in @('PGADMIN_IMAGE','TEMPORAL_UI_IMAGE')) {
                        $name="provider-$role"
                        $oldRecord=Join-Path $partialDirectory "$name.completed.json"
                        $record=Join-Path $Generation "$name.completed.json"
                        if ((Test-Path -LiteralPath $record) -or -not (Test-Path -LiteralPath $oldRecord)) { continue }
                        $old=Get-Content -LiteralPath $oldRecord -Raw | ConvertFrom-Json -AsHashtable
                        $oldMetadata=Join-Path $partialDirectory "$name.build.json"
                        $newMetadata=Join-Path $Generation "$name.build.json"
                        $hash=(Get-FileHash -LiteralPath $oldMetadata -Algorithm SHA256).Hash
                        $meta=Get-Content -LiteralPath $oldMetadata -Raw | ConvertFrom-Json -AsHashtable
                        $repository='nuxt-layers/desktop-provider-'+$role.ToLowerInvariant().Replace('_','-')
                        $oldTag="$($repository):clean-$partialRevision"
                        $tag="$($repository):clean-$Revision"
                        $id=$old.imageId
                        if ($id -notmatch '^sha256:[a-f0-9]{64}$' -or $old.tag -cne $oldTag -or $old.metadataHash -ne $hash -or $meta['containerimage.digest'] -cne $id -or (Get-LocalInfrastructureImageId $oldTag) -cne $id) { throw "Interrupted build evidence differs: $name" }
                        Assert-DesktopRuntimeImage $id $role
                        $actualSource=(docker image inspect --format '{{index .Config.Labels "org.nuxt-layers.desktop.source"}}' $id | Out-String).Trim()
                        if ($actualSource -cne $source[$role]) { throw "Interrupted provider source differs: $role" }
                        if (Test-Path -LiteralPath $newMetadata) {
                            if ((Get-FileHash -LiteralPath $newMetadata -Algorithm SHA256).Hash -ne $hash) { throw "Interrupted repair metadata differs: $name" }
                        } else { Copy-Item -LiteralPath $oldMetadata -Destination "$newMetadata.next"; [IO.File]::Move("$newMetadata.next",$newMetadata,$true) }
                        docker image tag $id $tag
                        if ((Get-LocalInfrastructureImageId $tag) -cne $id) { throw "Interrupted repair tag identity mismatch: $name" }
                        @{tag=$tag;imageId=$id;metadataHash=$hash;reusedFrom=$partialRevision} | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath "$record.next" -Encoding utf8
                        [IO.File]::Move("$record.next",$record,$true)
                        Write-Host "Reused exact completed administration image: $name"
                    }
                }
            } finally { $partialGuard.Dispose() }
        }
    } finally { $guard.Dispose() }
}

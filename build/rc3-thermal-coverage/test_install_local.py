"""Isolated variable-payload transaction cases; no real target/process queries."""
from pathlib import Path
import hashlib, importlib.util, json, os, tempfile, unittest

HERE=Path(__file__).resolve().parent
SCRIPT=HERE/'install_local.py'
DLL='mod/ZoneFPVNative.dll'
INPUT='mod/ZoneFPVInput.exe'
LUA=('mod/Scripts/thermal_backend.lua','mod/Scripts/vision.lua',
     'mod/Scripts/thermal_native_port.lua','mod/Scripts/thermal_wire.lua')
CURRENT=('mod/Scripts/main.lua', 'mod/Scripts/owner_context.lua', 'mod/Scripts/player_double.lua', 'mod/Scripts/thermal_backend.lua', 'mod/Scripts/vision.lua')
OLD_LIVE_GROUPS=(('mod/Scripts/aircraft_profiles.lua', 'mod/Scripts/pda_model.lua', 'mod/Scripts/pda_osd.lua', 'mod/Scripts/pda_text.lua'), ('mod/Scripts/flight.lua', 'mod/Scripts/thermal_material_pool.lua'), ('mod/ZoneFPVInput.exe', 'mod/Scripts/aircraft_physics.lua', 'mod/Scripts/environment.lua', 'mod/Scripts/flight_settings.lua'), ('mod/Scripts/visual_guard.lua',), ('mod/Scripts/resource_guard.lua',), ('mod/Scripts/player_guard.lua',), ('mod/Scripts/pda_menu.lua', 'mod/Scripts/npc_anchor.lua', 'mod/Scripts/scan_overlay.lua', 'mod/Scripts/fpv_particles.lua', 'mod/Scripts/leaf_world_visibility.lua', 'mod/Scripts/asset_loader.lua'), ('mod/Scripts/scan_view.lua', 'mod/Scripts/thermal_component_lease.lua', 'mod/Scripts/thermal_native_port.lua', 'mod/Scripts/thermal_wire.lua', 'mod/Scripts/vision_parts.lua', 'mod/ZoneFPVNative.dll'))
RETIRED_GROUPS=(('mod/ZoneFPVNative.dll',), ('mod/Scripts/thermal_backend.lua', 'mod/Scripts/vision.lua'), ('mod/ZoneFPVNative.dll', 'mod/Scripts/thermal_backend.lua', 'mod/Scripts/vision.lua', 'mod/Scripts/thermal_native_port.lua', 'mod/Scripts/thermal_wire.lua'), ('mod/ZoneFPVNative.dll', 'mod/Scripts/aircraft_physics.lua', 'mod/Scripts/flight.lua', 'mod/Scripts/main.lua', 'mod/Scripts/thermal_backend.lua', 'mod/Scripts/thermal_native_port.lua', 'mod/Scripts/vision.lua'), ('mod/ZoneFPVInput.exe', 'mod/Scripts/environment.lua', 'mod/Scripts/flight_settings.lua', 'mod/Scripts/thermal_component_lease.lua'), ('mod/ZoneFPVNative.dll', 'mod/Scripts/aircraft_physics.lua', 'mod/Scripts/main.lua', 'mod/Scripts/thermal_backend.lua', 'mod/Scripts/thermal_native_port.lua', 'mod/Scripts/vision.lua'), ('mod/Scripts/thermal_wire.lua',), ('mod/Scripts/thermal_native_port.lua', 'mod/Scripts/vision.lua', 'mod/ZoneFPVNative.dll', 'mod/Scripts/thermal_backend.lua'), ('mod/Scripts/main.lua',), ('mod/Scripts/vision.lua', 'mod/ZoneFPVNative.dll', 'mod/Scripts/thermal_backend.lua'), ('mod/Scripts/thermal_component_lease.lua',), ('mod/Scripts/thermal_wire.lua', 'mod/Scripts/thermal_native_port.lua'), ('mod/ZoneFPVNative.dll', 'mod/Scripts/main.lua', 'mod/Scripts/vision.lua', 'mod/Scripts/thermal_backend.lua'), ('mod/Scripts/main.lua', 'mod/Scripts/vision.lua', 'mod/Scripts/thermal_backend.lua'), ('mod/Scripts/pda_menu.lua',), ('mod/Scripts/asset_loader.lua',), ('mod/ZoneFPVNative.dll', 'mod/Scripts/thermal_native_port.lua', 'mod/Scripts/thermal_component_lease.lua', 'mod/Scripts/thermal_wire.lua'), ('mod/Scripts/fpv_particles.lua', 'mod/Scripts/vision.lua', 'mod/Scripts/thermal_backend.lua'), ('mod/Scripts/main.lua', 'mod/Scripts/scan_view.lua'), ('mod/Scripts/thermal_backend.lua', 'mod/Scripts/thermal_component_lease.lua', 'mod/Scripts/thermal_native_port.lua', 'mod/Scripts/thermal_wire.lua', 'mod/Scripts/player_double.lua', 'mod/Scripts/vision.lua', 'mod/ZoneFPVNative.dll'), ('mod/Scripts/main.lua', 'mod/Scripts/player_double.lua', 'mod/Scripts/thermal_backend.lua', 'mod/Scripts/vision.lua'))
OLD_LIVE=tuple(n for group in OLD_LIVE_GROUPS for n in group)
EXTRA=('mod/Scripts/visual_guard.lua','mod/Scripts/thermal_component_adapter.lua','mod/Scripts/config.lua')
ORDER=(DLL,*LUA[:2],EXTRA[0],'mod/Scripts/main.lua')

def sha(p):
    with Path(p).open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()

def put(p,data):
    p.parent.mkdir(parents=True,exist_ok=True)
    p.write_bytes(data if isinstance(data,bytes) else data.encode())

class Fixture:
    def __init__(self,order=ORDER):
        self.order=tuple(order)
        self.tmp=tempfile.TemporaryDirectory(prefix='ZoneFPV-coverage-fixture-');self.root=Path(self.tmp.name)
        spec=importlib.util.spec_from_file_location('coverage_fixture',SCRIPT)
        self.m=m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
        engine_source=m.ENGINE;m.ROOT=self.root;m.HERE=self.root/'build/rc3-thermal-coverage'
        m.ENGINE=self.root/'build/rc3-blueprint-view-fix/install_local.py';put(m.ENGINE,engine_source.read_bytes())
        m.PLAN=m.HERE/'REVIEWED_PLAN.json';m.BASE=self.root/'build/rc3-thermal-area-ready/LOCAL_INSTALL.json'
        m.ASSET_OWNER=self.root/'build/rc3-signed-depth-diagnostic/ASSET_OWNER_INSTALL.json'
        m.DLL_PAYLOAD=m.HERE/'ZoneFPVNative.dll'
        m.e.RUNTIME=self.root/'game/Mods/ZoneFPV';m.e.PAKS=self.root/'game/Paks/~mods'
        m.e.REPORT=m.HERE;m.e.BASELINE=m.BASE;m.e.SOURCE=self.root
        m.e.RUNTIME.mkdir(parents=True);m.e.PAKS.mkdir(parents=True)
        self.closed_calls=0
        def closed():self.closed_calls+=1
        m.e.closed=closed
        runtime={}
        members=tuple(dict.fromkeys((*CURRENT,*OLD_LIVE,*EXTRA)))
        for n in (*members,*(f'mod/fonts/{i:03}.bin' for i in range(134-len(members)))):
            put(m.e.installed(n),'old-installed:'+n);put(self.root/n,'old-installed:'+n)
            runtime[n]=sha(m.e.installed(n))
        put(self.root/DLL,'unstaged workspace DLL dc7547')
        m.SOURCE_DLL_SHA=sha(self.root/DLL);m.BASE_DLL_SHA=runtime[DLL]
        m.SOURCE_INPUT_SHA=sha(self.root/INPUT)
        rows={}
        for n in self.order:
            q=m.HERE/Path(n).name if n in (DLL,INPUT) else self.root/n
            put(q,'new manifest candidate:'+n)
            rows[n]={'path':q.relative_to(self.root).as_posix(),'sha256':sha(q)}
        self.dll_sha=rows.get(DLL,{}).get('sha256')
        (m.e.RUNTIME/'icons/binoculars').mkdir(parents=True)
        extras={}
        for i in range(101):
            n=('pref-' if i<35 else 'other-')+str(i)+'.txt';put(m.e.RUNTIME/n,'preserved:'+str(i));extras[n]=sha(m.e.RUNTIME/n)
        put(m.e.RUNTIME.parent/'mods.txt','ZoneFPV : 1\n')
        ids={n:m.e.file_id(m.e.installed(n)) for n in runtime}
        assets={};asset_tickets=[]
        for n in m.e.MOUNT_NAMES:
            put(m.e.PAKS/n,'unchanged signed-depth container:'+n);assets[n]=sha(m.e.PAKS/n)
            asset_tickets.append({'name':n,'committed':True,'ambiguous':False,'copy_verified':True,'identity':m.e.file_id(m.e.PAKS/n)})
        binding={'state':'assets_only_bundle_replaced_unverified_in_game','parent_receipt_sha256':m.ASSET_PARENT_RUNTIME_SHA,
            'parent_asset_receipt_sha256':'f17e2e8dd69e05cbff4f30827573a4afaeb093315f077bbb3c043d62e7036e0e',
            'root_mount_receipt_sha256':'98d428add05925b23aa8f15a5f5339584b9230f0156030cd58d04d14ee00027e',
            'transaction':'current-409-assets-only','containers_sha256':assets,'bundle_plan_sha256':'a'*64}
        self.owner={'state':'signed_depth_diagnostic_assets_installed_unverified_in_game',
            'paks_root':str(m.e.PAKS),'transaction':binding['transaction'],'mount_binding':binding,
            'assets':{'intents':asset_tickets},'asset_hashes':assets,
            'asset_identities':{t['name']:t['identity'] for t in asset_tickets}}
        put(m.ASSET_OWNER,json.dumps(self.owner));m.ASSET_OWNER_SHA=sha(m.ASSET_OWNER)
        current_tickets=[{'name':n,'committed':True,'ambiguous':False,'copy_verified':True,'identity':ids[n]} for n in CURRENT]
        current={'transaction':'current-7b48-five-files','intents':current_tickets}
        retired=[{'source_receipt':'old-owner-'+str(i),'source_receipt_sha256':format(i+1,'x')*64,
            'transaction':'retired-'+str(i),'ownership_lineage_only':True,'retired':True,
            'intents':[{'name':n,'committed':True,'ambiguous':False,'copy_verified':True,'identity':[111,i,333]} for n in names]}
            for i,names in enumerate(RETIRED_GROUPS)]
        old_live=[{'source_receipt':'old-runtime-'+str(i),'source_receipt_sha256':('a'if i==0 else'b')*64,
            'transaction':'previous-owner-'+str(i),'ownership_lineage_only':True,'retired':False,
            'intents':[{'name':n,'committed':True,'ambiguous':False,'copy_verified':True,'identity':ids[n]} for n in names]}
            for i,names in enumerate(OLD_LIVE_GROUPS)]
        self.base={'state':'thermal_area_ready_runtime_installed_unverified_in_game','target':str(m.e.RUNTIME),
            'transaction':current['transaction'],'verified_runtime_files':134,'runtime_hashes':runtime,
            'runtime_identities':ids,'preserved_preference_files':35,'preferences_sha256':dict(list(extras.items())[:35]),
            'runtime':current,'runtime_transaction':current,'intents':current_tickets,
            'replacement_identities':{n:ids[n] for n in CURRENT},'changed_runtime_files':list(CURRENT),'install_order':list(CURRENT),
            'baseline_receipt_sha256':'b'*64,
            'runtime_ownership_lineage':{'ownership_lineage_only':True,'retired':False,'groups':retired,'live_groups':old_live},
            'assets':self.owner['assets'],'asset_hashes':assets,'asset_identities':self.owner['asset_identities'],
            'mount_binding':binding,'asset_owner_receipt':str(m.ASSET_OWNER),'asset_owner_receipt_sha256':m.ASSET_OWNER_SHA,
            'asset_replacement_order':[],'parent_asset_replacement_order':list(m.e.MOUNT_NAMES)}
        put(m.BASE,json.dumps(self.base));m.BASE_SHA=m.e.BASELINE_SHA=m.e.MOUNT_SHA=sha(m.BASE)
        put(m.HERE/'install_local.py',SCRIPT.read_bytes());put(m.HERE/'test_install_local.py',Path(__file__).read_bytes())
        put(m.HERE/'installer-tests.log','isolated fixture review placeholder')
        self.handoff=(m.HERE/'fixture-candidate.json').relative_to(self.root).as_posix()
        pins={r['path']:r['sha256'] for r in rows.values()}
        put(self.root/self.handoff,json.dumps({'schema':1,'state':'thermal_coverage_runtime_candidate_frozen',
            'baseline_sha256':m.BASE_SHA,'asset_owner_receipt_sha256':m.ASSET_OWNER_SHA,
            'runtime_payloads':rows,'source_sha256':pins}))
        review={'state':'closed_no_material_finding','installer_sha256':sha(SCRIPT),
            'tests_sha256':sha(m.HERE/'test_install_local.py'),'test_log_sha256':sha(m.HERE/'installer-tests.log')}
        put(m.HERE/'installer-independent-review.json',json.dumps(review));self.review=sha(m.HERE/'installer-independent-review.json')
    def prepare(self):return self.m.prepare(self.review,self.handoff,sha(self.root/self.handoff))['plan_sha256']
    def close(self):self.tmp.cleanup()

class ReentryInstaller(unittest.TestCase):
    def setUp(self):self.f=Fixture()
    def tearDown(self):self.f.close()

    def test_success_variable_count_retired_replaced_and_live_unchanged_lineage(self):
        spec=importlib.util.spec_from_file_location('actual_two_second_lineage',SCRIPT)
        actual=importlib.util.module_from_spec(spec);spec.loader.exec_module(actual)
        real=actual.baseline()
        self.assertEqual(tuple(real['install_order']),CURRENT)
        self.assertEqual(tuple(tuple(t['name'] for t in g['intents']) for g in real['runtime_ownership_lineage']['groups']),RETIRED_GROUPS)
        self.assertEqual(tuple(tuple(t['name'] for t in g['intents']) for g in real['runtime_ownership_lineage']['live_groups']),OLD_LIVE_GROUPS)
        for partition in (ORDER,(DLL,),(DLL,*LUA,*EXTRA[:2]),(DLL,INPUT,*LUA,*EXTRA)):
            actual.ORDER=partition
            lineage=actual.runtime_lineage()
            prior=[t for owner in real['runtime_ownership_lineage']['live_groups'] for t in owner['intents']]+real['intents']
            self.assertEqual(lineage['groups'][:21],real['runtime_ownership_lineage']['groups'])
            self.assertEqual([t for g in lineage['groups'][21:] for t in g['intents']],[t for t in prior if t['name'] in partition])
            self.assertEqual([t for g in lineage['live_groups'] for t in g['intents']],[t for t in prior if t['name'] not in partition])
        for order in (ORDER,(DLL,),(DLL,*LUA,*EXTRA[:2]),(DLL,INPUT,*LUA,*EXTRA),
                      (DLL,*LUA,*EXTRA,*(f'mod/fonts/{i:03}.bin' for i in range(24)))):
            with self.subTest(replacements=len(order)):
                f=Fixture(order);m=f.m
                try:
                    put(m.e.RUNTIME/'pref-0.txt','fresh preference before prepare')
                    # Use an untouched member for initial foreign-identity proof.
                    # Recreating a future replacement basename immediately before
                    # CAS would exercise NTFS creation-time tunnelling instead.
                    q=m.e.installed('mod/fonts/100.bin');old=q.with_suffix('.held');os.replace(q,old);put(q,old.read_bytes())
                    with self.assertRaises(RuntimeError):f.prepare()
                    self.assertFalse(m.PLAN.exists());q.unlink();os.replace(old,q)
                    m.apply(f.prepare());r=json.loads((m.HERE/'LOCAL_INSTALL.json').read_text())
                    self.assertEqual(m.ORDER,tuple(order));self.assertEqual(r['state'],'thermal_coverage_runtime_installed_unverified_in_game')
                    self.assertEqual(r['changed_runtime_files'],list(order));self.assertEqual(r['install_order'],list(order))
                    self.assertEqual([t['name'] for t in r['intents']],list(order));self.assertEqual(len(r['intents']),len(order))
                    self.assertEqual(r['runtime'],r['runtime_transaction']);self.assertEqual(len(r['runtime_hashes']),134)
                    for n in r['runtime_hashes']:
                        if n in order:
                            self.assertNotEqual(r['runtime_identities'][n],f.base['runtime_identities'][n])
                            self.assertEqual(sha(m.e.installed(n)),sha(m.payload_path(n)))
                        else:
                            self.assertEqual(r['runtime_identities'][n],f.base['runtime_identities'][n])
                            self.assertEqual(r['runtime_hashes'][n],f.base['runtime_hashes'][n])
                    self.assertEqual(sha(f.root/DLL),m.SOURCE_DLL_SHA)
                    self.assertEqual(sha(f.root/INPUT),m.SOURCE_INPUT_SHA)
                    lineage=r['runtime_ownership_lineage'];self.assertEqual(lineage['groups'][:21],f.base['runtime_ownership_lineage']['groups'])
                    prior=[t for group in f.base['runtime_ownership_lineage']['live_groups'] for t in group['intents']]+f.base['intents']
                    newly_retired=[t for g in lineage['groups'][21:] for t in g['intents']]
                    self.assertEqual(newly_retired,[t for t in prior if t['name'] in order])
                    live=[t for g in lineage['live_groups'] for t in g['intents']]
                    self.assertEqual(live,[t for t in prior if t['name'] not in order])
                    self.assertEqual(len(live)+len(newly_retired),30)
                    self.assertEqual(lineage['retired'],not bool(live))
                    for k in ('assets','asset_hashes','asset_identities','mount_binding'):self.assertEqual(r[k],f.owner[k])
                    self.assertEqual(r['asset_owner_receipt_sha256'],m.ASSET_OWNER_SHA);self.assertEqual(r['asset_replacement_order'],[])
                    self.assertEqual(len(r['preferences_sha256']),35);self.assertEqual(len(r['other_files_sha256']),66);self.assertEqual(len(r['directories']),4)
                    backup=Path(r['backup'])
                    for n in order:self.assertEqual(sha(backup/n),f.base['runtime_hashes'][n])
                    self.assertEqual(len([q for q in (backup/'mod').rglob('*') if q.is_file()]),len(order))
                    self.assertEqual(len(list((backup/'preserved').glob('*.txt'))),101);self.assertEqual(sha(backup/'baseline-receipt.json'),m.BASE_SHA)
                finally:f.close()

    def test_second_commit_failure_restores_only_committed_runtime_in_reverse(self):
        f=self.f;m=f.m;replace=m.e.replace_file;events=[];forwards=[]
        def fail(*a,**kw):
            restoring=Path(a[0]).is_relative_to(m.HERE/'backups');events.append((restoring,str(a[1])));replace(*a,**kw)
            if not restoring:
                forwards.append(str(a[1]))
                if len(forwards)==2:raise OSError('after second commit')
        m.e.replace_file=fail
        with self.assertRaises(OSError):m.apply(f.prepare())
        self.assertEqual([n for restore,n in events if restore],list(reversed(forwards)))
        self.assertEqual(forwards,[str(m.e.installed(n)) for n in ORDER[:2]])
        for n in ORDER:self.assertEqual(sha(m.e.installed(n)),f.base['runtime_hashes'][n])
        for n in ORDER[2:]:self.assertEqual(m.e.file_id(m.e.installed(n)),f.base['runtime_identities'][n])
        self.assertFalse((m.HERE/'LOCAL_INSTALL.json').exists())
        for n in m.e.MOUNT_NAMES:self.assertEqual(m.e.file_id(m.e.PAKS/n),f.owner['asset_identities'][n])

    def test_manifest_addition_or_staged_workspace_binary_refused_before_target_backup(self):
        for fault in ('addition','staged_dll','staged_input'):
            with self.subTest(fault=fault):
                f=Fixture();m=f.m
                try:
                    if fault=='addition':
                        q=f.root/f.handoff;manifest=json.loads(q.read_text())
                        name='mod/Scripts/unlisted-runtime.lua';put(f.root/name,'unlisted runtime')
                        manifest['runtime_payloads'][name]={'path':name,'sha256':sha(f.root/name)}
                        manifest['source_sha256'][name]=sha(f.root/name);put(q,json.dumps(manifest))
                    else:put(f.root/(DLL if fault=='staged_dll' else INPUT),'workspace binary was staged')
                    before={n:(sha(m.e.installed(n)),m.e.file_id(m.e.installed(n))) for n in f.base['runtime_hashes']}
                    with self.assertRaises(RuntimeError):f.prepare()
                    self.assertFalse(m.PLAN.exists());self.assertFalse((m.HERE/'backups').exists())
                    self.assertEqual(before,{n:(sha(m.e.installed(n)),m.e.file_id(m.e.installed(n))) for n in before})
                finally:f.close()

    def test_foreign_same_hash_remaining_payload_after_two_commits_blocks_all_rollback(self):
        f=self.f;m=f.m;replace=m.e.replace_file;restores=[];forwards=0;foreign=[]
        def fail(*a,**kw):
            nonlocal forwards
            if Path(a[0]).is_relative_to(m.HERE/'backups'):restores.append(str(a[1]))
            replace(*a,**kw);forwards+=1
            if forwards==2:
                q=m.e.installed(ORDER[-1]);tmp=q.with_suffix('.foreign');put(tmp,q.read_bytes());os.replace(tmp,q);foreign.append(m.e.file_id(q))
                raise OSError('foreign same-hash remaining Wire after two owned commits')
        m.e.replace_file=fail
        with self.assertRaises(RuntimeError):m.apply(f.prepare())
        self.assertFalse(restores);self.assertEqual(m.e.file_id(m.e.installed(ORDER[-1])),foreign[0])
        self.assertEqual(sha(m.e.installed(ORDER[-1])),f.base['runtime_hashes'][ORDER[-1]])
        for n in ORDER[:2]:self.assertEqual(sha(m.e.installed(n)),sha(m.payload_path(n)))
        self.assertFalse((m.HERE/'LOCAL_INSTALL.json').exists())

    def test_game_appears_after_first_commit_blocks_remaining_and_rollback(self):
        f=self.f;m=f.m;plan=f.prepare();replace=m.e.replace_file;events=[];game_open=False
        def closed():
            f.closed_calls+=1
            if game_open:raise RuntimeError('fixture process gate now open')
        def appears(*a,**kw):
            nonlocal game_open
            events.append(Path(a[0]).is_relative_to(m.HERE/'backups'));replace(*a,**kw);game_open=True
        m.e.closed=closed;m.e.replace_file=appears
        with self.assertRaises(RuntimeError):m.apply(plan)
        journal=json.loads(next((m.HERE/'backups').glob('*/transaction.json')).read_text());self.assertIn('process gate',journal['rollback_error'])
        self.assertEqual(events,[False]);self.assertEqual(sha(m.e.installed(DLL)),f.dll_sha)
        self.assertFalse((m.HERE/'LOCAL_INSTALL.json').exists())
        for n in LUA:self.assertEqual(m.e.file_id(m.e.installed(n)),f.base['runtime_identities'][n])

    def test_publication_failure_reverses_all_payloads_and_marks_only_owned_receipt(self):
        for foreign in (False,True):
            with self.subTest(foreign_receipt=foreign):
                f=Fixture();m=f.m;write=m.write_new_json;foreign_id=[]
                def fail(path,value,published=None):
                    if Path(path).name=='POST_INSTALL_VERIFICATION.json':
                        if foreign:
                            q=m.HERE/'LOCAL_INSTALL.json';tmp=q.with_suffix('.foreign');put(tmp,q.read_bytes());os.replace(tmp,q);foreign_id.append(m.e.file_id(q))
                        raise OSError('publication failure after LOCAL receipt')
                    return write(path,value,published)
                m.write_new_json=fail
                try:
                    with self.assertRaises(OSError):m.apply(f.prepare())
                    for n in ORDER:self.assertEqual(sha(m.e.installed(n)),f.base['runtime_hashes'][n])
                    q=m.HERE/'LOCAL_INSTALL.json';r=json.loads(q.read_text())
                    if foreign:
                        self.assertEqual(m.e.file_id(q),foreign_id[0]);self.assertEqual(r['state'],'thermal_coverage_runtime_installed_unverified_in_game')
                    else:
                        self.assertEqual(r['state'],'rolled_back_exact_runtime_replacements');self.assertTrue(all(t['rolled_back'] for t in r['intents']))
                    self.assertFalse((m.HERE/'POST_INSTALL_VERIFICATION.json').exists())
                finally:f.close()

if __name__=='__main__':unittest.main(verbosity=2)

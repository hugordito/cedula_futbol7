import { readFileSync } from 'node:fs';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { doc, getDoc, setDoc, updateDoc, deleteDoc, writeBatch, serverTimestamp, collection, getDocs } from 'firebase/firestore';

const projectId = 'demo-arena-reglas';
if (process.env.FIRESTORE_EMULATOR_HOST !== '127.0.0.1:8080' &&
    process.env.FIRESTORE_EMULATOR_HOST !== 'localhost:8080') {
  throw new Error('Solo se permite ejecutar esta prueba en el emulador local.');
}
const env = await initializeTestEnvironment({ projectId, firestore: {
  host: '127.0.0.1', port: 8080, rules: readFileSync(new URL('./firestore.rules', import.meta.url), 'utf8')
}});
const admin = env.authenticatedContext('admin').firestore();
const crono = env.authenticatedContext('crono').firestore();
const inactivo = env.authenticatedContext('inactivo').firestore();
const anon = env.unauthenticatedContext().firestore();
const cat = 'Y2F0ZWdvcmlh';
const local = 'equipo_a', visitante = 'equipo_b';
const categoria = { id:'cat1', torneo:'Interno', categoria:'2016', creadaEn:'2026-12-10T00:00:00Z', clave:cat };
const estado = (uid, version, temporada, accion, referencia, datos='[]') => ({ claveCategoria:cat, temporada, version, datos, accion, referencia, usuario:uid, actualizadoEn:serverTimestamp() });
const indice = (uid, versionEstado, temporada, accion, referencia, encuentros={}) => ({ claveCategoria:cat, temporada, versionEstado, encuentros, accion, referencia, usuario:uid, actualizadoEn:serverTimestamp() });
const equipo = (id,nombre,claveNombre) => ({id,nombre,torneo:'Interno',categoria:'2016',categoriaId:'cat1',claveCategoria:cat,claveNombre,jugadores:[{id:'jug_'+id,nombre:'Jugador '+id,numero:1}],version:1});
const partidoId = 'AAAAAAAAAAAAAAAAAAAA';
const fechaClave = '2026-12-10', jornadaClave = '1';
const encuentro = `${fechaClave}|${jornadaClave}|${local}|${visitante}`;
const cabecera = (uid,id) => ({id,usuario:uid,cantidadFirmas:0,guardadoEn:serverTimestamp()});
const partido = (uid,id) => ({...cabecera(uid,id),torneo:'interno',claveCategoria:cat,localId:local,visitanteId:visitante,temporada:1,fechaClave,jornadaClave,claveEncuentro:encuentro,datos:JSON.stringify({id,temporada:1,torneo:'Interno',categoria:'2016'})});
const ref = (db,path) => doc(db,path);
function categoriaCompleta(db,uid) {
  const b=writeBatch(db);
  b.set(ref(db,`categorias/${cat}`),categoria);
  b.set(ref(db,`estado_disciplina/${cat}`),estado(uid,1,1,'inicio',cat));
  b.set(ref(db,`indices_encuentros/${cat}--1`),indice(uid,1,1,'inicio',cat));
  return b.commit();
}
function guardar(db,uid,id,{version=2,omitirFirma=false,encuentros={[encuentro]:id},altas=false,archivar=false}={}) {
  const b=writeBatch(db);
  b.set(ref(db,`cedulas/${id}`),partido(uid,id));
  if (!omitirFirma) b.set(ref(db,`firmas_cedulas/${id}`),{...cabecera(uid,id),datos:'{}'});
  b.set(ref(db,`estado_disciplina/${cat}`),estado(uid,version,1,'partido',id));
  b.set(ref(db,`indices_encuentros/${cat}--1`),indice(uid,version,1,'partido',id,encuentros));
  if (altas) {
    for (const idEquipo of [local,visitante]) {
      b.update(ref(db,`equipos/${idEquipo}`),{
        version:2,
        jugadores:[{id:'jug_'+idEquipo,nombre:'Jugador '+idEquipo,numero:1},
          {id:'nuevo_'+idEquipo,nombre:'Alta de prueba',numero:2}],
      });
    }
  }
  if (archivar) b.update(ref(db,`categorias/${cat}`),{
    archivada:true,archivadaPor:uid,archivadaEn:serverTimestamp(),
  });
  return b.commit();
}
function asignar(db,uid,datos='[]'){
  const id=partidoId+'_jug_equipo_a';
  const b=writeBatch(db);
  b.set(ref(db,`asignaciones_sancion/${id}`),{id,partidoId,equipoId:local,jugadorId:'jug_equipo_a',claveCategoria:cat,temporada:1,partidos:2,usuario:uid,asignadaEn:serverTimestamp()});
  b.set(ref(db,`estado_disciplina/${cat}`),estado(uid,3,1,'asignacion',id,datos));
  return b.commit();
}
function cerrar(db,uid){
  const id='CCCCCCCCCCCCCCCCCCCC';
  const b=writeBatch(db);
  b.set(ref(db,`temporadas_archivadas/${id}`),{id,claveCategoria:cat,temporada:1,versionEstado:3,sanciones:'[]',resultados:'{}',usuario:uid,cerradaEn:serverTimestamp()});
  b.set(ref(db,`estado_disciplina/${cat}`),estado(uid,4,2,'cierre',id));
  b.set(ref(db,`indices_encuentros/${cat}--2`),indice(uid,4,2,'cierre',id));
  return b.commit();
}
let aprobadas=0, fallidas=0;
async function prueba(nombre, fn){
  try { await fn(); aprobadas++; console.log('OK - '+nombre); }
  catch(e){ fallidas++; console.error('FALLO - '+nombre+'\n'+e); }
}
try {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async ctx => {
    const db=ctx.firestore();
    await Promise.all([
      setDoc(ref(db,'usuarios/admin'),{activo:true,rol:'administrador'}),
      setDoc(ref(db,'usuarios/crono'),{activo:true,rol:'cronometrista'}),
      setDoc(ref(db,'usuarios/inactivo'),{activo:false,rol:'cronometrista'}),
    ]);
  });
  await prueba('Administrador consulta su perfil',()=>assertSucceeds(getDoc(ref(admin,'usuarios/admin'))));
  await prueba('Cronometrista no consulta perfil ajeno',()=>assertFails(getDoc(ref(crono,'usuarios/admin'))));
  await prueba('Cronometrista no modifica su rol',()=>assertFails(updateDoc(ref(crono,'usuarios/crono'),{rol:'administrador'})));
  await prueba('Sin sesión no consulta categorías',()=>assertFails(getDocs(collection(anon,'categorias'))));
  await prueba('Usuario inactivo no consulta categorías',()=>assertFails(getDocs(collection(inactivo,'categorias'))));
  await prueba('Administrador no crea categoría incompleta',()=>assertFails(setDoc(ref(admin,`categorias/${cat}`),categoria)));
  await prueba('Cronometrista no crea categoría completa',()=>assertFails(categoriaCompleta(crono,'crono')));
  await prueba('Administrador crea categoría, disciplina e índice juntos',()=>assertSucceeds(categoriaCompleta(admin,'admin')));
  await prueba('Cronometrista consulta categoría',()=>assertSucceeds(getDoc(ref(crono,`categorias/${cat}`))));
  await prueba('Cronometrista crea equipos con reserva de nombre',async()=>{
    const b=writeBatch(crono);
    for(const [id,nombre,clave] of [[local,'Equipo A','nombre_a'],[visitante,'Equipo B','nombre_b']]){
      b.set(ref(crono,`equipos/${id}`),equipo(id,nombre,clave));
      b.set(ref(crono,`nombres_equipos/${clave}`),{equipoId:id});
    }
    await assertSucceeds(b.commit());
  });
  await prueba('Cédula sin firmas vinculadas rechazada',()=>assertFails(guardar(crono,'crono',partidoId,{omitirFirma:true})));
  await prueba('Cédula aislada rechazada',()=>assertFails(setDoc(ref(crono,`cedulas/${partidoId}`),partido('crono',partidoId))));
  await prueba('Cronometrista guarda cuatro documentos vinculados',()=>assertSucceeds(guardar(crono,'crono',partidoId)));
  await prueba('Administrador consulta cédula y firmas',async()=>{
    for(const col of ['cedulas','firmas_cedulas']){
      const s=await assertSucceeds(getDoc(ref(admin,`${col}/${partidoId}`)));
      if(!s.exists()) throw new Error('Documento faltante');
    }
  });
  await prueba('Cronometrista no consulta historial',()=>assertFails(getDocs(collection(crono,'cedulas'))));
  await prueba('Administrador no modifica cédula guardada',()=>assertFails(updateDoc(ref(admin,`cedulas/${partidoId}`),{datos:'{}'})));
  await prueba('Administrador no elimina cédula guardada',()=>assertFails(deleteDoc(ref(admin,`cedulas/${partidoId}`))));
  await prueba('Encuentro duplicado rechazado',()=>assertFails(guardar(crono,'crono','BBBBBBBBBBBBBBBBBBBB',{version:3})));
  await prueba('Cronometrista no asigna suspensión',()=>assertFails(asignar(crono,'crono')));
  await prueba('Administrador vincula asignación con estado',()=>assertSucceeds(asignar(admin,'admin')));
  await prueba('Cronometrista no cierra temporada',()=>assertFails(cerrar(crono,'crono')));
  await prueba('Administrador archiva y abre nueva temporada',()=>assertSucceeds(cerrar(admin,'admin')));
  await prueba('Estado e índice de temporada 2 existen',async()=>{
    const e=await getDoc(ref(admin,`estado_disciplina/${cat}`));
    const i=await getDoc(ref(admin,`indices_encuentros/${cat}--2`));
    if(e.data()?.temporada!==2 || !i.exists() || Object.keys(i.data().encuentros).length!==0) throw new Error('Estado final incorrecto');
  });
  // Fixtures de capacidad: datos artificiales solo en el emulador.
  // Se prepara el índice sin reproducir centenares de cédulas completas.
  async function prepararCapacidad(cantidad) {
    const entradas = Object.fromEntries(Array.from({length:cantidad}, (_,i) => [
      `2026-01-01|j${i}|${local}|${visitante}`,
      String(i).padStart(20,'0'),
    ]));
    const version = cantidad + 1;
    await env.withSecurityRulesDisabled(async ctx => {
      const db=ctx.firestore();
      const b=writeBatch(db);
      b.set(ref(db,`estado_disciplina/${cat}`),estado('admin',version,1,'inicio',cat));
      b.set(ref(db,`indices_encuentros/${cat}--1`),indice('admin',version,1,'inicio',cat,entradas));
      await b.commit();
    });
    return {entradas, version};
  }
  await prueba('Se permite registrar el encuentro número 500', async()=>{
    const {entradas,version}=await prepararCapacidad(499);
    const id='DDDDDDDDDDDDDDDDDDDD';
    await assertSucceeds(guardar(crono,'crono',id,{version:version+1,encuentros:{...entradas,[encuentro]:id}}));
    const i=await getDoc(ref(admin,`indices_encuentros/${cat}--1`));
    if(Object.keys(i.data().encuentros).length!==500 || i.data().encuentros[encuentro]!==id) throw new Error('El índice no tiene 500 encuentros');
  });
  await prueba('Se rechaza el encuentro 501 sin escrituras parciales', async()=>{
    const {entradas,version}=await prepararCapacidad(500);
    const id='EEEEEEEEEEEEEEEEEEEE';
    await assertFails(guardar(crono,'crono',id,{version:version+1,encuentros:{...entradas,[encuentro]:id}}));
    const i=await getDoc(ref(admin,`indices_encuentros/${cat}--1`));
    const e=await getDoc(ref(admin,`estado_disciplina/${cat}`));
    const c=await getDoc(ref(admin,`cedulas/${id}`));
    const f=await getDoc(ref(admin,`firmas_cedulas/${id}`));
    if(Object.keys(i.data().encuentros).length!==500 || i.data().encuentros[encuentro]!==undefined || e.data().version!==version || c.exists() || f.exists()) throw new Error('Hubo una escritura parcial');
  });
  // Retirar del historial sin modificar ningún dato deportivo.
  const cedulaRef = ref(admin,`cedulas/${partidoId}`);
  const firmaRef = ref(admin,`firmas_cedulas/${partidoId}`);
  const marca = uid => ({historialEliminado:true, eliminadoPor:uid, eliminadoEn:serverTimestamp()});
  function retirar(db,uid,extra={}) {
    const b=writeBatch(db);
    b.update(ref(db,`cedulas/${partidoId}`),{...marca(uid),...extra});
    b.delete(ref(db,`firmas_cedulas/${partidoId}`));
    return b.commit();
  }
  await prueba('Cronometrista no retira cédulas ni firmas',()=>assertFails(retirar(crono,'crono')));
  await prueba('Administrador no puede borrar firmas aisladamente',()=>assertFails(deleteDoc(firmaRef)));
  await prueba('Administrador no puede marcar historial sin borrar firmas',()=>assertFails(updateDoc(cedulaRef,marca('admin'))));
  await prueba('No se puede cambiar el resultado al retirar del historial',()=>assertFails(retirar(admin,'admin',{datos:'{}'})));
  await prueba('No se puede suplantar al administrador que retira la cédula',()=>assertFails(retirar(admin,'otro')));
  await prueba('Retiro atómico conserva cédula, disciplina, índice, asignación y archivo',async()=>{
    const rutas=[`cedulas/${partidoId}`,`estado_disciplina/${cat}`,`indices_encuentros/${cat}--1`,`asignaciones_sancion/${partidoId}_jug_equipo_a`,`temporadas_archivadas/CCCCCCCCCCCCCCCCCCCC`];
    const antes=await Promise.all(rutas.map(async ruta=>(await getDoc(ref(admin,ruta))).data()));
    if(antes.some(x=>!x)) throw new Error('Falta documento de la prueba previa');
    await assertSucceeds(retirar(admin,'admin'));
    const despues=await Promise.all(rutas.map(async ruta=>(await getDoc(ref(admin,ruta))).data()));
    if(!despues[0]?.historialEliminado || despues[0].eliminadoPor!=='admin' || !despues[0].eliminadoEn) throw new Error('Falta marca de retiro');
    const {historialEliminado,eliminadoPor,eliminadoEn,...deportivo}=despues[0];
    // JSON completo de los datos originales, incluido el mapa del índice.
    const { isDeepStrictEqual }=await import('node:util');
    if(!isDeepStrictEqual(deportivo,antes[0]) || despues.slice(1).some((d,i)=>!isDeepStrictEqual(d,antes[i+1]))) throw new Error('Se modificó un registro deportivo');
    if((await getDoc(firmaRef)).exists()) throw new Error('Las firmas no se eliminaron');
  });
  await prueba('No se puede restaurar la marca del historial',()=>assertFails(updateDoc(cedulaRef,{historialEliminado:false})));
  await prueba('No se puede eliminar el registro deportivo retirado',()=>assertFails(deleteDoc(cedulaRef)));
  await prueba('No se pueden recrear las firmas retiradas',()=>assertFails(setDoc(firmaRef,{...cabecera('admin',partidoId),datos:'{}'})));

  // Retirar categorías: conservar datos, impedir escrituras deportivas nuevas.
  const catRef=ref(admin,`categorias/${cat}`);
  const marcarCategoria=uid=>({archivada:true,archivadaPor:uid,archivadaEn:serverTimestamp()});
  const cat2='Y2F0ZWdvcmlhMg';
  const cat3='Y2F0ZWdvcmlhMw';
  await env.withSecurityRulesDisabled(async ctx=>{
    const db=ctx.firestore();
    await setDoc(ref(db,`categorias/${cat2}`),{...categoria,id:'cat2',categoria:'2017',clave:cat2});
    await setDoc(ref(db,`categorias/${cat3}`),{...categoria,id:'cat3',torneo:'Otro',clave:cat3});
  });
  await prepararCapacidad(0);
  const altaId='FFFFFFFFFFFFFFFFFFFF';
  await prueba('Guardar partido con altas en ambos equipos sigue permitido',async()=>{
    await assertSucceeds(guardar(crono,'crono',altaId,{altas:true}));
    for(const id of [local,visitante]) {
      const d=(await getDoc(ref(admin,`equipos/${id}`))).data();
      if(d.version!==2 || d.jugadores.length!==2) throw new Error('Alta no guardada');
    }
  });
  await prepararCapacidad(0);
  await prueba('Cronometrista no archiva categorías',()=>assertFails(updateDoc(ref(crono,`categorias/${cat}`),marcarCategoria('crono'))));
  await prueba('Administrador no puede cambiar nombre mientras archiva',()=>assertFails(updateDoc(catRef,{...marcarCategoria('admin'),torneo:'Otro'})));
  await prueba('Administrador no puede suplantar al autor de archivo',()=>assertFails(updateDoc(catRef,marcarCategoria('otro'))));
  await prueba('Administrador no borra físicamente una categoría',()=>assertFails(deleteDoc(catRef)));
  const simultaneo='GGGGGGGGGGGGGGGGGGGG';
  await prueba('No se puede guardar un partido y archivar su categoría en el mismo lote',async()=>{
    await assertFails(guardar(admin,'admin',simultaneo,{archivar:true}));
    if((await getDoc(catRef)).data().archivada===true || (await getDoc(ref(admin,`cedulas/${simultaneo}`))).exists()) throw new Error('Escritura parcial');
  });
  await prueba('Administrador retira torneo sin cambiar equipos, resultados ni otras categorías',async()=>{
    const rutas=[`equipos/${local}`,`equipos/${visitante}`,`cedulas/${partidoId}`,`cedulas/${altaId}`,`firmas_cedulas/${altaId}`,`estado_disciplina/${cat}`,`indices_encuentros/${cat}--1`,`asignaciones_sancion/${partidoId}_jug_equipo_a`,`temporadas_archivadas/CCCCCCCCCCCCCCCCCCCC`,`categorias/${cat3}`];
    const leer=()=>Promise.all(rutas.map(async ruta=>(await getDoc(ref(admin,ruta))).data()));
    const antes=await leer();
    if(antes.some(x=>!x)) throw new Error('Datos de prueba incompletos');
    const b=writeBatch(admin);
    for(const clave of [cat,cat2]) b.update(ref(admin,`categorias/${clave}`),marcarCategoria('admin'));
    await assertSucceeds(b.commit());
    for(const clave of [cat,cat2]) {
      const d=(await getDoc(ref(admin,`categorias/${clave}`))).data();
      if(d.archivada!==true || d.archivadaPor!=='admin' || !d.archivadaEn) throw new Error('Categoría sin archivar');
    }
    const {isDeepStrictEqual}=await import('node:util');
    if(!isDeepStrictEqual(antes,await leer())) throw new Error('Se modificaron datos protegidos');
  });
  await prueba('No se puede reactivar una categoría sin un cierre vinculado',async()=>{
    await assertFails(updateDoc(catRef,{archivada:false}));
    await assertFails(setDoc(catRef,categoria));
  });
  await prueba('No se pueden crear equipos en una categoría archivada',async()=>{
    const b=writeBatch(crono);
    b.set(ref(crono,'equipos/equipo_c'),equipo('equipo_c','Equipo C','nombre_c'));
    b.set(ref(crono,'nombres_equipos/nombre_c'),{equipoId:'equipo_c'});
    await assertFails(b.commit());
    if((await getDoc(ref(admin,'equipos/equipo_c'))).exists()) throw new Error('Alta parcial');
  });
  await prueba('No se puede editar plantilla archivada',()=>assertFails(updateDoc(ref(crono,`equipos/${local}`),{version:3})));
  await prueba('No se guardan partidos en categoría archivada, tampoco como administrador',async()=>{
    const id='HHHHHHHHHHHHHHHHHHHH';
    await assertFails(guardar(crono,'crono',id));
    await assertFails(guardar(admin,'admin',id));
    if((await getDoc(ref(admin,`cedulas/${id}`))).exists() || (await getDoc(ref(admin,`firmas_cedulas/${id}`))).exists()) throw new Error('Guardado parcial');
  });

  // Nuevo escenario independiente: reutilización de un nombre con historial real de prueba.
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async ctx => {
    const db=ctx.firestore();
    await Promise.all([
      setDoc(ref(db,'usuarios/admin'),{activo:true,rol:'administrador'}),
      setDoc(ref(db,'usuarios/crono'),{activo:true,rol:'cronometrista'}),
    ]);
  });
  await assertSucceeds(categoriaCompleta(admin,'admin'));
  const altaEquipo = (db,d) => {
    const b=writeBatch(db);
    b.set(ref(db,`equipos/${d.id}`),d);
    b.set(ref(db,`nombres_equipos/${d.claveNombre}`),{equipoId:d.id});
    return b.commit();
  };
  await assertSucceeds(altaEquipo(crono,equipo(local,'Equipo A','nombre_a')));
  await assertSucceeds(altaEquipo(crono,equipo(visitante,'Equipo B','nombre_b')));
  await assertSucceeds(guardar(crono,'crono',partidoId));
  const sancionesPrevias=JSON.stringify([{id:'sancion_de_prueba',partidos:2}]);
  await assertSucceeds(asignar(admin,'admin',sancionesPrevias));
  await assertSucceeds(updateDoc(catRef,marcarCategoria('admin')));
  const nuevaId='RRRRRRRRRRRRRRRRRRRR';
  const nuevaCategoria={...categoria,id:nuevaId,reutilizada:true,creadaEn:'2026-12-11T00:00:00Z'};
  function recrear(db,uid,{catDatos=nuevaCategoria,omitirArchivo=false,omitirIndice=false,sanciones='[]',temporada=2,version=4,refId=nuevaId}={}) {
    const b=writeBatch(db);
    b.set(ref(db,`categorias/${cat}`),catDatos);
    if(!omitirArchivo) b.set(ref(db,`temporadas_archivadas/${refId}`),{id:refId,claveCategoria:cat,temporada:1,versionEstado:3,sanciones:sancionesPrevias,resultados:JSON.stringify({idsPartidos:[partidoId]}),usuario:uid,cerradaEn:serverTimestamp()});
    b.set(ref(db,`estado_disciplina/${cat}`),estado(uid,version,temporada,'cierre',refId,sanciones));
    if(!omitirIndice) b.set(ref(db,`indices_encuentros/${cat}--${temporada}`),indice(uid,version,temporada,'cierre',refId));
    return b.commit();
  }
  await prueba('Cronometrista no puede reutilizar nombres archivados',()=>assertFails(recrear(crono,'crono')));
  await prueba('No se reutiliza categoría sin archivar el estado anterior',()=>assertFails(recrear(admin,'admin',{omitirArchivo:true})));
  await prueba('No se reutiliza categoría sin inicializar el índice nuevo',()=>assertFails(recrear(admin,'admin',{omitirIndice:true})));
  await prueba('No se reutiliza categoría conservando sanciones activas',()=>assertFails(recrear(admin,'admin',{sanciones:'[{}]'})));
  await prueba('No se puede reutilizar el identificador anterior',()=>assertFails(recrear(admin,'admin',{catDatos:{...nuevaCategoria,id:categoria.id}})));
  await prueba('Reutilización atómica conserva el historial y prepara una inscripción vacía',async()=>{
    const rutas=[`equipos/${local}`,`equipos/${visitante}`,`cedulas/${partidoId}`,`firmas_cedulas/${partidoId}`,`indices_encuentros/${cat}--1`,`asignaciones_sancion/${partidoId}_jug_equipo_a`];
    const leer=()=>Promise.all(rutas.map(async ruta=>(await getDoc(ref(admin,ruta))).data()));
    const antes=await leer();
    const estadoAntes=(await getDoc(ref(admin,`estado_disciplina/${cat}`))).data();
    await assertSucceeds(recrear(admin,'admin'));
    const c=(await getDoc(catRef)).data(), e=(await getDoc(ref(admin,`estado_disciplina/${cat}`))).data(), i=(await getDoc(ref(admin,`indices_encuentros/${cat}--2`))).data(), a=(await getDoc(ref(admin,`temporadas_archivadas/${nuevaId}`))).data();
    const {isDeepStrictEqual}=await import('node:util');
    if(!isDeepStrictEqual(antes,await leer()) || c.id!==nuevaId || c.archivada===true || e.temporada!==2 || e.version!==4 || e.datos!=='[]' || Object.keys(i.encuentros).length || a.sanciones!==estadoAntes.datos || a.temporada!==1) throw new Error('Reutilización inconsistente');
  });
  await prueba('El mismo nombre activo no puede volver a crearse',()=>assertFails(recrear(admin,'admin')));
  await prueba('No se puede editar un equipo de la inscripción anterior',()=>assertFails(updateDoc(ref(crono,`equipos/${local}`),{version:2})));
  const nuevoLocal='equipo_nuevo_a', nuevoVisitante='equipo_nuevo_b';
  const nuevoEquipo=(id,nombre,reserva)=>({...equipo(id,nombre,reserva),categoriaId:nuevaId});
  await prueba('Nuevo equipo debe usar la reserva de la nueva inscripción',()=>assertFails(altaEquipo(crono,nuevoEquipo(nuevoLocal,'Equipo A','reserva_incorrecta'))));
  await prueba('Se permiten nombres de equipos de una inscripción anterior',async()=>{
    await assertSucceeds(altaEquipo(crono,nuevoEquipo(nuevoLocal,'Equipo A',`${nuevaId}_nombre_a`)));
    await assertSucceeds(altaEquipo(crono,nuevoEquipo(nuevoVisitante,'Equipo B',`${nuevaId}_nombre_b`)));
  });
  await prueba('Se sigue rechazando un equipo duplicado dentro de la nueva inscripción',()=>assertFails(altaEquipo(crono,nuevoEquipo('equipo_duplicado','Equipo A',`${nuevaId}_nombre_a`))));
  function guardarNueva(db,uid,id,l,v){
    const key=`${fechaClave}|${jornadaClave}|${l}|${v}`;
    const b=writeBatch(db);
    b.set(ref(db,`cedulas/${id}`),{...partido(uid,id),localId:l,visitanteId:v,temporada:2,claveEncuentro:key,datos:JSON.stringify({id,temporada:2,torneo:'Interno',categoria:'2016'})});
    b.set(ref(db,`firmas_cedulas/${id}`),{...cabecera(uid,id),datos:'{}'});
    b.set(ref(db,`estado_disciplina/${cat}`),estado(uid,5,2,'partido',id));
    b.set(ref(db,`indices_encuentros/${cat}--2`),indice(uid,5,2,'partido',id,{[key]:id}));
    return b.commit();
  }
  await prueba('Equipos de la inscripción anterior no pueden registrar encuentros nuevos',()=>assertFails(guardarNueva(crono,'crono','IIIIIIIIIIIIIIIIIIII',local,visitante)));
  await prueba('Equipos de la inscripción nueva pueden guardar su primer partido',()=>assertSucceeds(guardarNueva(crono,'crono','JJJJJJJJJJJJJJJJJJJJ',nuevoLocal,nuevoVisitante)));
  await prueba('Se permite editar jugadores de un equipo de la nueva inscripción',()=>assertSucceeds(updateDoc(ref(crono,`equipos/${nuevoLocal}`),{version:2})));
  await prueba('Se puede retirar y reutilizar por segunda vez sin reiniciar numeración histórica',async()=>{
    await assertSucceeds(updateDoc(catRef,marcarCategoria('admin')));
    const siguienteId='SSSSSSSSSSSSSSSSSSSS';
    const b=writeBatch(admin);
    b.set(catRef,{...nuevaCategoria,id:siguienteId});
    b.set(ref(admin,`temporadas_archivadas/${siguienteId}`),{id:siguienteId,claveCategoria:cat,temporada:2,versionEstado:5,sanciones:'[]',resultados:'{}',usuario:'admin',cerradaEn:serverTimestamp()});
    b.set(ref(admin,`estado_disciplina/${cat}`),estado('admin',6,3,'cierre',siguienteId));
    b.set(ref(admin,`indices_encuentros/${cat}--3`),indice('admin',6,3,'cierre',siguienteId));
    await assertSucceeds(b.commit());
    const e=(await getDoc(ref(admin,`estado_disciplina/${cat}`))).data();
    if(e.temporada!==3 || !(await getDoc(ref(admin,`temporadas_archivadas/${nuevaId}`))).exists()) throw new Error('Se perdió el archivo anterior');
  });

} finally {
  await env.cleanup();
}
console.log(`\nRESULTADO: ${aprobadas} aprobadas, ${fallidas} fallidas de ${aprobadas+fallidas}.`);
if(fallidas) process.exitCode=1;

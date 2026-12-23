// Produit les cas de référence des calories et des muscles avec le VRAI code de la webapp FitTrack :
//   node scripts/workout-calories-cases.mjs <chemin du dépôt FitTrack>
// puis réécrit Packages/FadioCore/Tests/FadioFeaturesTests/WorkoutCaloriesReference.swift. Relancer quand la méthode change.
import { pathToFileURL } from "url"; import fs from "fs"; import os from "os"; import path from "path";
const W=path.join(process.argv[2],"src","lib")+path.sep;
const c=await import(pathToFileURL(W+"workoutCalories.js"));
// `muscleFocus.js` importe sans extension (réglage du bundler) : on le relit avec le chemin complet.
const tmp=path.join(fs.mkdtempSync(path.join(os.tmpdir(),"fadio-")),"focus.mjs");
fs.writeFileSync(tmp,fs.readFileSync(W+"muscleFocus.js","utf8").replace('"./trainingLoad"',JSON.stringify(pathToFileURL(W+"trainingLoad.js").href)));
const mf=await import(pathToFileURL(tmp));
const T0=Date.parse("2026-12-23T17:00:00.000Z");
const ex=(o)=>({key:"",name:"",category:"strength",equipment:"barbell",defaultUnit:"kg",primaryMuscles:[],secondaryMuscles:[],...o});
const BENCH=ex({key:"bench_press",name:"Développé couché",primaryMuscles:["pectorals"],secondaryMuscles:["triceps","delts"],isCompound:true});
const LAT=ex({key:"lateral_raise",name:"Élévations latérales",equipment:"dumbbell",primaryMuscles:["delts"],secondaryMuscles:["traps"]});
const DIPS=ex({key:"dips",name:"Dips",equipment:"bodyweight",primaryMuscles:["triceps"],secondaryMuscles:["chest"],isCompound:true});
const SQUAT=ex({key:"squat",name:"Squat",primaryMuscles:["quads"],secondaryMuscles:["glutes","Hamstrings"],isCompound:true});
const CURL=ex({key:"curl",name:"Curl",equipment:"dumbbell",primaryMuscles:["biceps"],target:"biceps"});
const PLANK=ex({key:"plank",name:"Gainage",category:"strength",equipment:"bodyweight",defaultUnit:"duration",primaryMuscles:["abs"]});
const TREAD=ex({key:"treadmill",name:"Tapis de course",category:"cardio",equipment:"machine",defaultUnit:"distance"});
const TAPIS=ex({key:"",name:"Tapis",category:"cardio",equipment:"machine",defaultUnit:"distance"});
const WALK=ex({key:"walking",name:"Marche",category:"cardio",equipment:"",defaultUnit:"distance"});
const BIKE=ex({key:"cycling",name:"Vélo",category:"cardio",equipment:"machine",defaultUnit:"duration"});
const ROW=ex({key:"rower",name:"Rameur",category:"cardio",equipment:"machine",defaultUnit:"duration"});
const ELSE=ex({key:"other_cardio",name:"Danse",category:"cardio",equipment:"",defaultUnit:"duration"});
const FOOT=ex({key:"football",name:"Football",category:"sport",equipment:"",defaultUnit:"duration"});
const YOGA=ex({key:"yoga",name:"Yoga",category:"mobility",equipment:"",defaultUnit:"duration"});
const PULLDOWN=ex({key:"x",name:"Machine perso",category:"strength",equipment:"machine",primaryMuscles:[],bodyPart:"upper legs"});
const rep=(n,o)=>Array.from({length:n},()=>({...o}));
let clock=T0; const stamp=(sets,gap)=>sets.map(s=>{clock+=gap*1000;return{...s,loggedAt:new Date(clock).toISOString()}});
const E=(info,sets,o={})=>({info,sets,...o});
const cases=[];
const add=(name,weightKg,durationSec,exercises)=>cases.push({name,weightKg,durationSec,exercises});
add("muscu avec repos prévus",78,3000,[E(BENCH,rep(4,{reps:8,weightKg:47.5}),{restSec:120}),E(CURL,rep(3,{reps:12,weightKg:12}))]);
clock=T0;{const a=[],b=[],d=[];for(let i=0;i<3;i++){a.push(...stamp([{reps:10,weightKg:22,intensityRpe:8}],i?95:0));b.push(...stamp([{reps:15,weightKg:8}],50));d.push(...stamp([{reps:12,weightKg:10,intensityRpe:9}],45))}add("triset mesuré",77.8,2460,[E(BENCH,a,{supersetGroup:"A",restSec:90}),E(LAT,b,{supersetGroup:"A",restSec:90}),E(DIPS,d,{supersetGroup:"A",restSec:90})])}
clock=T0;add("séries validées en bloc, repos plafonnés",78,1500,[E(SQUAT,stamp(rep(5,{reps:5,weightKg:120}),2),{restSec:240}),E(PULLDOWN,rep(4,{reps:22,weightKg:60}),{restSec:0})]);
add("séance trop courte",90,300,[E(BENCH,rep(6,{reps:10,weightKg:100}),{restSec:180})]);
add("course en fractionné",78,1900,[E(TREAD,[{durationSec:600,distanceKm:1.5},{durationSec:300,distanceKm:1.25,avgInclinePct:1},{durationSec:900,distanceKm:2.4,elevationGainM:30,avgHr:150}])]);
add("marche en pente",78.4,1800,[E(WALK,[{durationSec:1800,distanceKm:2.5,avgInclinePct:10}])]);
add("marche à pente sans effet",78.4,1800,[E(WALK,[{durationSec:1800,distanceKm:3,avgInclinePct:2}])]);
add("tapis entre marche et course",82,1200,[E(TAPIS,[{durationSec:600,distanceKm:1.1666},{durationSec:600,distanceKm:1.0,avgInclinePct:45}])]);
add("effort impossible plafonné",70,1200,[E(TREAD,[{durationSec:1200,distanceKm:5,avgInclinePct:40}])]);
add("vélo avec vitesse",70,3600,[E(BIKE,[{durationSec:1800,distanceKm:12},{durationSec:1800,distanceKm:7}])]);
add("vélo et rameur sans vitesse",70,3600,[E(BIKE,[{durationSec:1200}]),E(ROW,[{durationSec:900,distanceKm:3}])]);
add("cardio sans allure ni nom",65,1800,[E(ELSE,[{durationSec:1500,avgInclinePct:4}])]);
add("tour sans durée",78,1800,[E(TREAD,[{distanceKm:3}]),E(CURL,rep(2,{reps:10,weightKg:14}))]);
add("sport et mobilité",60,4500,[E(FOOT,[{durationSec:3000}]),E(YOGA,rep(3,{durationSec:120}))]);
add("gainage et muscu",78,1200,[E(PLANK,rep(3,{durationSec:45}),{restSec:45}),E(DIPS,rep(3,{reps:9,weightKg:30}),{restSec:100})]);
add("muscu puis course, longue séance",78,12000,[E(BENCH,rep(4,{reps:8,weightKg:47.5}),{restSec:120}),E(LAT,rep(3,{reps:15}),{supersetGroup:"B",restSec:90}),E(DIPS,rep(3,{reps:0}),{supersetGroup:"B"}),E(TREAD,[{durationSec:1200,distanceKm:3.2,avgInclinePct:1.5}])]);
add("exercice sans fiche",78,1800,[{info:null,customName:"Course en forêt",sets:[{durationSec:1200,distanceKm:3.3}]},{info:null,customName:"Presse maison",sets:rep(3,{reps:10,weightKg:80})}]);
add("aucune série",78,7200,[]);
add("sans poids",0,1800,[E(BENCH,rep(3,{reps:8,weightKg:40}))]);
add("sans durée",78,0,[E(BENCH,rep(3,{reps:8,weightKg:40}))]);
add("cardio sans durée",78,900,[E(ELSE,[{distanceKm:3}])]);
const js=x=>({id:x.id,exercise:x.info||undefined,customName:x.customName,restSecDefault:x.restSec,supersetGroup:x.supersetGroup,sets:x.sets.map(s=>({...s,isCompleted:true}))});
const out=cases.map(k=>{k.exercises.forEach((e,i)=>e.id="e"+i);const session={exercises:k.exercises.map(js)};
const r={};for(const i of c.WORKOUT_INTENSITY_KEYS){const v=c.estimateWorkoutActiveCalories({session,profile:{currentWeightKg:k.weightKg},durationSec:k.durationSec,intensity:i});r[i]=v.available?{kcal:v.activeCalories,low:v.rangeLow,high:v.rangeHigh,met:v.met,effort:v.effortSec,idle:v.idleSec,items:v.items.map(t=>t.kcal),mets:v.items.map(t=>t.met),notes:v.breakdown.notes,spread:v.breakdown.spread,density:v.breakdown.densityFactor,muscle:v.breakdown.muscleFactor,rest:v.breakdown.restSource}:{reason:v.reason}}
return{...k,suggested:c.suggestWorkoutIntensity(session),hasCardio:c.workoutHasCardio(session),expected:r}});
for(const k of out)k.muscles=mf.sessionMuscleFocus(k.exercises.map(js)).map(m=>({group:m.group,sets:m.sets,intensity:m.intensity}));
const target=new URL("../Packages/FadioCore/Tests/FadioFeaturesTests/WorkoutCaloriesReference.swift",import.meta.url);
fs.writeFileSync(target,'// Fichier produit par scripts/workout-calories-cases.mjs : ne pas modifier à la main.\nlet workoutCaloriesReference = #"""\n'+"[\n"+out.map(k=>JSON.stringify(k)).join(",\n")+"\n]\n"+'"""#\n');
console.log(out.length+" cas : "+out.map(k=>k.name+" "+(k.expected.sustained.kcal??k.expected.sustained.reason)).join(", "));

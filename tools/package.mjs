// ZIP sin paquetes externos: almacena permisos Unix para Finder/Archive Utility.
import {readFile,writeFile,readdir,mkdir} from 'node:fs/promises';
import {resolve,dirname} from 'node:path';
import {fileURLToPath} from 'node:url';
const root=resolve(dirname(fileURLToPath(import.meta.url)),'..');
const table=Array.from({length:256},(_,n)=>{for(let k=0;k<8;k++)n=n&1?0xedb88320^(n>>>1):n>>>1;return n>>>0;});
function crc(bytes){let c=0xffffffff;for(const b of bytes)c=table[(c^b)&255]^(c>>>8);return(c^0xffffffff)>>>0;}
export async function zip(entries,target){
  const local=[],central=[];let offset=0;
  const now=new Date(),date=((now.getUTCFullYear()-1980)<<9)|((now.getUTCMonth()+1)<<5)|now.getUTCDate();
  for(const entry of entries){
    const name=Buffer.from(entry.name),data=entry.data??Buffer.alloc(0),sum=crc(data);
    const h=Buffer.alloc(30);h.writeUInt32LE(0x04034b50);h.writeUInt16LE(20,4);h.writeUInt16LE(0x800,6);h.writeUInt16LE(date,12);h.writeUInt32LE(sum,14);h.writeUInt32LE(data.length,18);h.writeUInt32LE(data.length,22);h.writeUInt16LE(name.length,26);local.push(h,name,data);
    const c=Buffer.alloc(46);c.writeUInt32LE(0x02014b50);c.writeUInt16LE(0x314,4);c.writeUInt16LE(20,6);c.writeUInt16LE(0x800,8);c.writeUInt16LE(date,14);c.writeUInt32LE(sum,16);c.writeUInt32LE(data.length,20);c.writeUInt32LE(data.length,24);c.writeUInt16LE(name.length,28);c.writeUInt32LE(((entry.mode*65536)+(entry.name.endsWith('/')?16:0))>>>0,38);c.writeUInt32LE(offset,42);central.push(c,name);offset+=30+name.length+data.length;
  }
  const directory=Buffer.concat(central),end=Buffer.alloc(22);end.writeUInt32LE(0x06054b50);end.writeUInt16LE(entries.length,8);end.writeUInt16LE(entries.length,10);end.writeUInt32LE(directory.length,12);end.writeUInt32LE(offset,16);
  await writeFile(target,Buffer.concat([...local,directory,end]));
  const check=await readFile(target);let p=0;
  for(const entry of entries){const nl=check.readUInt16LE(p+26),size=check.readUInt32LE(p+18),data=check.subarray(p+30+nl,p+30+nl+size);if(crc(data)!==check.readUInt32LE(p+14)||!data.equals(entry.data??Buffer.alloc(0)))throw Error('ZIP integrity failure');p+=30+nl+size;}
}
async function build(){
  const destination=resolve(root,'dist');await mkdir(destination,{recursive:true});
  const clientRoot=resolve(root,'client/Mac Battery Tester');
  const client=[{name:'Mac Battery Tester/',mode:0o40755}];
  for(const e of await readdir(clientRoot,{withFileTypes:true})){
    if(e.name==='Resultados')continue;
    if(!e.isFile())throw Error('Unexpected client directory');
    let data=await readFile(resolve(clientRoot,e.name));
    if(e.name==='Servidor.txt')data=Buffer.from('# Sin configurar: no se envian informes.\n');
    client.push({name:'Mac Battery Tester/'+e.name,mode:/\.(sh|command)$/.test(e.name)?0o100755:0o100644,data});
  }
  if(!client.some(x=>x.name.endsWith('/Servidor.txt')))client.push({name:'Mac Battery Tester/Servidor.txt',mode:0o100644,data:Buffer.from('# Sin configurar: no se envian informes.\n')});
  client.push({name:'Mac Battery Tester/Resultados/',mode:0o40777});
  await zip(client,resolve(destination,'Mac-Battery-Tester-Portatil.zip'));
  const source=[{name:'mac-battery-tester/',mode:0o40755}];
  async function walk(path,prefix){
    for(const e of await readdir(path,{withFileTypes:true})){
      if(['.git','.test-output','Resultados','dist','data','node_modules'].includes(e.name)||e.name==='.env'||e.name==='Servidor.txt'||e.name.endsWith('.sqlite')||e.name.includes('.sqlite-')||e.name.includes('.tmp.'))continue;
      if(e.isSymbolicLink())throw Error('Source symlink refused');
      if(e.isDirectory()){source.push({name:prefix+e.name+'/',mode:0o40755});await walk(resolve(path,e.name),prefix+e.name+'/');}
      else source.push({name:prefix+e.name,mode:/\.(sh|command)$/.test(e.name)?0o100755:0o100644,data:await readFile(resolve(path,e.name))});
    }
  }
  await walk(root,'mac-battery-tester/');
  await zip(source,resolve(destination,'Mac-Battery-tester-Codigo.zip'));
  console.log('ZIP de cliente y código verificados en dist/; sin mediciones ni URL de producción.');
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url))await build();

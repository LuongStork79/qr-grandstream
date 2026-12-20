package vn.clgcom.qrkho;
import android.content.Context;
import android.content.SharedPreferences;
import androidx.work.*;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.TimeUnit;
import org.json.JSONObject;

final class Sheet {
    private static final String JOB="clg-sheet-sync";
    static final class Reply {
        final boolean ok, duplicate;
        final String code;
        Reply(boolean a,boolean b,String c){ok=a;duplicate=b;code=c;}
    }
    static SharedPreferences config(Context c){return c.getSharedPreferences("clg_settings",Context.MODE_PRIVATE);}
    static String endpoint(Context c){return config(c).getString("endpoint","");}
    static String normalizeEndpoint(String raw){
        try{
            URI u=new URI(raw.trim());
            if(!"https".equalsIgnoreCase(u.getScheme())||!"script.google.com".equalsIgnoreCase(u.getHost())
                ||u.getPort()!=-1||u.getRawUserInfo()!=null||u.getRawQuery()!=null||u.getRawFragment()!=null
                ||u.getRawPath()==null||!u.getRawPath().matches("/macros/s/[A-Za-z0-9_-]+/exec"))return null;
            return "https://script.google.com"+u.getRawPath();
        }catch(URISyntaxException e){return null;}
    }
    static Reply request(String endpoint,String token,Store.Row row)throws Exception{
        if(normalizeEndpoint(endpoint)==null||!Labels.token(token))return new Reply(false,false,"INVALID");
        JSONObject payload=new JSONObject().put("token",token);
        if(row!=null){
            JSONObject data=new JSONObject().put("project",row.project).put("mac",row.mac).put("serial",row.serial).put("scannedAt",row.time());
            String pwd=row.password(); if(pwd!=null)data.put("pwd",pwd);
            payload.put("row",data);
        }
        HttpURLConnection c=(HttpURLConnection)new URL(endpoint).openConnection();
        try{
            c.setRequestMethod("POST");c.setInstanceFollowRedirects(false);c.setDoOutput(true);
            c.setConnectTimeout(10000);c.setReadTimeout(22000);
            c.setRequestProperty("Content-Type","application/json");
            byte[] bytes=payload.toString().getBytes(StandardCharsets.UTF_8);
            c.setFixedLengthStreamingMode(bytes.length);
            try(OutputStream out=c.getOutputStream()){out.write(bytes);}
            int status=c.getResponseCode();
            if(status==302||status==303){
                String location=c.getHeaderField("Location");
                if(location==null)return new Reply(false,false,"REDIRECT");
                URI next=new URI(location);
                if(!"https".equalsIgnoreCase(next.getScheme())||!"script.googleusercontent.com".equalsIgnoreCase(next.getHost())
                    ||next.getRawUserInfo()!=null||next.getPort()!=-1)return new Reply(false,false,"REDIRECT");
                c.disconnect();
                c=(HttpURLConnection)next.toURL().openConnection();
                c.setInstanceFollowRedirects(false);c.setConnectTimeout(10000);c.setReadTimeout(22000);
                status=c.getResponseCode();
            }
            if(status!=200)return new Reply(false,false,"HTTP_"+status);
            ByteArrayOutputStream buffer=new ByteArrayOutputStream();
            try(InputStream in=c.getInputStream()){
                byte[] v=new byte[1024]; int n;
                while((n=in.read(v))!=-1){ if(buffer.size()+n>4096)return new Reply(false,false,"RESPONSE");buffer.write(v,0,n);}
            }
            JSONObject answer=new JSONObject(buffer.toString("UTF-8"));
            return new Reply(answer.optBoolean("ok"),answer.optBoolean("duplicate"),answer.optString("code"));
        }finally{c.disconnect();}
    }
    static void connect(Context c,String endpoint,String token)throws Exception{
        if(!config(c).edit().putString("endpoint",endpoint).putString("tokenBox",Vault.protect(token,"sheet:"+endpoint)).remove("syncErr").commit())
            throw new IOException("Could not save settings");
        enqueue(c);
    }
    static void remove(Context c){
        config(c).edit().remove("endpoint").remove("tokenBox").remove("syncErr").apply();
        WorkManager.getInstance(c).cancelUniqueWork(JOB);
    }
    static void enqueue(Context c){
        if(endpoint(c).isEmpty())return;
        Constraints constraints=new Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build();
        OneTimeWorkRequest req=new OneTimeWorkRequest.Builder(SheetWorker.class).setConstraints(constraints)
             .setBackoffCriteria(BackoffPolicy.EXPONENTIAL,15,TimeUnit.SECONDS).build();
        WorkManager.getInstance(c).enqueueUniqueWork(JOB,ExistingWorkPolicy.KEEP,req);
    }
}

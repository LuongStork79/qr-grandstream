package vn.clgcom.qrkho;
import android.content.Context;
import androidx.annotation.NonNull;
import androidx.work.Worker;
import androidx.work.WorkerParameters;
import java.util.List;

public final class SheetWorker extends Worker {
    public SheetWorker(@NonNull Context context,@NonNull WorkerParameters params){super(context,params);}
    @NonNull @Override public Result doWork(){
        Context c=getApplicationContext();
        String endpoint=Sheet.endpoint(c);
        if(endpoint.isEmpty())return Result.success();
        String box=Sheet.config(c).getString("tokenBox","");
        try(Store storage=new Store(c)){
            String token;
            try{token=Vault.reveal(box,"sheet:"+endpoint);}catch(Exception invalid){
                Sheet.config(c).edit().putString("syncErr","KEYSTORE").apply();return Result.failure();
            }
            long limit=System.currentTimeMillis()+3*60*1000;
            while(!isStopped()&&endpoint.equals(Sheet.endpoint(c))&&System.currentTimeMillis()<limit){
                List<Store.Row> pending=storage.pending(endpoint,16);
                if(pending.isEmpty())return Result.success();
                for(Store.Row row:pending){
                    if(isStopped()||!endpoint.equals(Sheet.endpoint(c)))return Result.success();
                    Sheet.Reply answer=Sheet.request(endpoint,token,row);
                    if(answer.ok||"DUPLICATE".equals(answer.code)){
                        storage.processed(row.id,endpoint,!answer.ok);
                        Sheet.config(c).edit().remove("syncErr").apply();
                    }else{
                        Sheet.config(c).edit().putString("syncErr",answer.code).apply();
                        return permanent(answer.code)?Result.failure():Result.retry();
                    }
                    if(System.currentTimeMillis()>=limit)return Result.retry();
                }
            }
            return Result.retry();
        }catch(Exception ignored){
            Sheet.config(c).edit().putString("syncErr","NETWORK").apply();return Result.retry();
        }
    }
    private boolean permanent(String code){
        return "SCHEMA".equals(code)||"UNAUTHORIZED".equals(code)||"SETUP".equals(code)||"INVALID".equals(code)||"REDIRECT".equals(code);
    }
}
